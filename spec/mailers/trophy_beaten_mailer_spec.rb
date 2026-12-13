# frozen_string_literal: true

require 'rails_helper'

# S2F-033: "Your 24-inch walleye record was just beaten", sent to the previous
# holder by TrophyBeatenNoticeJob. It names the species, the category and both
# measurements, never the new holder or where either fish was caught, and
# carries its own typed one-click opt-out (type trophy_beaten).
RSpec.describe TrophyBeatenMailer, type: :mailer do
  include ActiveSupport::Testing::TimeHelpers

  around { |example| freeze_time { example.run } }

  let(:site) { Rails.configuration.x.mailer_site_url }
  let(:walleye) { create(:fish, name: 'Walleye') }
  let(:previous_holder) { create(:user, email: 'previous.holder@example.com', display_name: 'Old Record Ollie') }
  let(:new_holder) { create(:user, email: 'new.holder@example.com', display_name: 'Newfound Nellie') }
  let(:previous_spot) do
    create(:spot, name: 'Secret Cove Honey Hole', city: 'Brainerd', state: 'Minnesota', country: 'USA',
                  location: 'North Arm Narrows', address: '12 Bait Shop Road', lat: 46.358123, long: -94.200456,
                  users: [previous_holder])
  end
  let(:new_spot) do
    create(:spot, name: 'Hidden Walleye Reef', city: 'Walker', state: 'Wisconsin', country: 'USA',
                  location: 'South Point Bar', address: '99 Dockside Lane', lat: 47.101987, long: -94.587321,
                  users: [new_holder])
  end
  let!(:previous_catch) do
    create(:catch, :public, :with_photo, user: previous_holder, fish: walleye, spot: previous_spot,
                                         length: 24, weight: 5.2)
  end
  let!(:new_catch) do
    create(:catch, :public, :with_photo, user: new_holder, fish: walleye, spot: new_spot, length: 26, weight: 6.8)
  end
  let(:length_trophy) { Trophy.find_by!(fish: walleye, category: :length) }
  let(:weight_trophy) { Trophy.find_by!(fish: walleye, category: :weight) }
  let(:mail) { described_class.record_beaten(previous_holder, length_trophy, previous_catch) }

  def html(message) = message.html_part.body.decoded
  def text(message) = message.text_part.body.decoded

  def visible_text(message)
    Nokogiri::HTML(html(message)).text.squish
  end

  def query(url) = Rack::Utils.parse_query(URI.parse(url).query)

  it 'names the species, category and both measurements and links to the Trophy Case' do
    expect(length_trophy.catch).to eq(new_catch)

    expect(mail.to).to eq([previous_holder.email])
    expect(mail.from).to eq(['scott@spot2fish.com'])
    expect(mail.subject).to eq('Your 24-inch walleye record was just beaten')

    line = 'A 26-inch walleye now holds the Longest Walleye trophy. Time to get back on the water.'
    expect(visible_text(mail)).to include(line)
    expect(text(mail).squish).to include(line)

    button = Nokogiri::HTML(html(mail)).css('a').find { |a| a.text.strip == 'See the Trophy Case' }
    expect(button).to be_present
    expect(button['href']).to eq("#{site}/trophies")
    expect(button['style']).to include('background-color')
    expect(text(mail)).to include("See the Trophy Case: #{site}/trophies")
  end

  it 'uses pounds for a weight record' do
    expect(weight_trophy.catch).to eq(new_catch)

    message = described_class.record_beaten(previous_holder, weight_trophy, previous_catch)

    expect(message.subject).to eq('Your 5.2-pound walleye record was just beaten')
    expect(visible_text(message)).to include('A 6.8-pound walleye now holds the Heaviest Walleye trophy.')
  end

  it 'drops a trailing .0 from whole measurements' do
    previous_catch.update_column(:length, 24.0)

    expect(mail.subject).to eq('Your 24-inch walleye record was just beaten')
  end

  it 'rounds a measurement to one decimal' do
    previous_catch.update_column(:weight, 5.24)

    message = described_class.record_beaten(previous_holder, weight_trophy, previous_catch)

    expect(message.subject).to eq('Your 5.2-pound walleye record was just beaten')
  end

  it 'carries no angler name and no location of either catch' do
    bodies = [html(mail), text(mail), mail.subject]
    forbidden = [
      new_holder.name, new_holder.display_name, new_holder.email,
      previous_holder.name, # the greeting does not need it either
      *[previous_spot, new_spot].flat_map do |spot|
        [spot.name, spot.city, spot.state, spot.location, spot.address, spot.location_label,
         spot.lat.to_s, spot.long.to_s, spot.lat.round(2).to_s, spot.long.round(2).to_s,
         spot.display_lat(nil).to_s, spot.display_long(nil).to_s]
      end
    ]

    bodies.each do |body|
      forbidden.each { |value| expect(body).not_to include(value), "leaked #{value.inspect}" }
      expect(body).not_to match(%r{/(spots|profiles|catches|fishing-spots)/})
    end
    expect(mail.to).to eq([previous_holder.email])
  end

  it 'never loads either spot or the new holder' do
    spot_loads = 0
    callback = ->(*, payload) { spot_loads += 1 if payload[:sql].to_s.include?('FROM "spots"') }

    ActiveSupport::Notifications.subscribed(callback, 'sql.active_record') do
      fresh = described_class.record_beaten(previous_holder.reload, Trophy.find(length_trophy.id),
                                            Catch.find(previous_catch.id))
      fresh.body # render
    end

    expect(spot_loads).to eq(0)
  end

  it 'carries the typed unsubscribe link and headers' do
    link = Nokogiri::HTML(html(mail)).css('a').find { |a| a.text.strip == 'Unsubscribe' }['href']

    expect(link).to start_with("#{site}/unsubscribe?token=")
    expect(query(link)['type']).to eq('trophy_beaten')
    expect(User.find_by_token_for(:unsubscribe, query(link)['token'])).to eq(previous_holder)
    expect(mail['List-Unsubscribe'].value).to eq("<#{link}>")
    expect(mail['List-Unsubscribe-Post'].value).to eq('List-Unsubscribe=One-Click')
    expect(text(mail)).to include("Unsubscribe from these notices: #{link}")
  end

  it 'carries the typed link even with signed_unsubscribe off' do
    allow(FeatureFlag).to receive(:enabled?).and_call_original
    allow(FeatureFlag).to receive(:enabled?).with(:signed_unsubscribe, anything).and_return(false)

    expect(query(mail['List-Unsubscribe'].value.delete_prefix('<').delete_suffix('>'))['type']).to eq('trophy_beaten')
  end
end
