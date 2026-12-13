# frozen_string_literal: true

require 'rails_helper'

# S2F-012: the "Your spots are waiting" recap. Built from the member's own
# logbook only: no coordinates, map, address or other member's data, and a
# typed (winback) one-click unsubscribe. Nothing sends it yet (S2F-015 does,
# behind the winback_email flag).
RSpec.describe WinbackMailer, type: :mailer do
  include ActiveSupport::Testing::TimeHelpers

  let(:now) { Time.zone.local(2026, 12, 13, 12) }
  let(:site) { Rails.configuration.x.mailer_site_url }
  let(:user) { create(:user, email: 'recap.member@example.com', display_name: 'Lapsed Larry') }
  let(:mail) { described_class.recap(user.id) }

  def html(message) = Nokogiri::HTML((message.html_part || message).body.decoded)

  def body_text(message) = html(message).text.squish

  def link_named(message, text) = html(message).css('a').find { |a| a.text.squish == text }

  around { |example| travel_to(now) { example.run } }

  it 'renders the recap from the member\'s own logbook' do
    home = create(:spot, users: [user], name: 'cedar cove')
    create(:spot, users: [user])
    create(:spot, users: [user], deleted_at: now - 1.day)
    walleye = create(:fish, name: 'Walleye')
    create(:catch, user: user, spot: home, fish: walleye, length: 24.0, weight: 2.5,
                   caught_at: Time.zone.local(2026, 9, 3, 8), created_at: now - 60.days)
    create(:catch, :spotless, user: user, length: 12.0, weight: 1.0, caught_at: now - 70.days)
    create(:trip, users: [user], creator: user, name: 'Lake Erie weekend',
                  start_date: Time.zone.local(2026, 10, 4, 7), end_date: Time.zone.local(2026, 10, 6, 7))
    create(:trip, users: [user], creator: user, name: 'Future trip', start_date: now + 5.days, end_date: now + 6.days)

    expect(mail.to).to eq([user.email])
    expect(mail.from).to eq(['scott@spot2fish.com'])
    expect(mail.subject).to eq('🎣 Your spots are waiting')

    text = body_text(mail)
    expect(text).to include('Lapsed Larry')
    expect(text).to include('2 saved spots')
    expect(text).to include('Walleye')
    expect(text).to include('2.5 lb · 24.0 in')
    expect(text).to include('Sep 3, 2026')
    expect(text).to include('cedar cove')
    expect(text).to include('Lake Erie weekend')
    expect(text).to include('Oct 4, 2026')
    expect(text).not_to include('Future trip')
    expect(text).not_to include(user.email)

    button = link_named(mail, 'Log a catch')
    expect(button['href']).to eq("#{site}/catches/new")
    expect(button['class'].split).to include('m3-btn', 'm3-btn--filled')
  end

  it 'says "1 saved spot" for a single spot' do
    create(:spot, users: [user])

    expect(body_text(mail)).to include('1 saved spot')
    expect(body_text(mail)).not_to include('1 saved spots')
  end

  it 'omits empty sections' do
    text = body_text(mail)

    expect(text).to include('Lapsed Larry')
    expect(text).to include('0 saved spots')
    expect(html(mail).css('#winback-best-catch')).to be_empty
    expect(html(mail).css('#winback-last-trip')).to be_empty
    expect(text).not_to include('Best catch')
    expect(text).not_to include('Last trip')
    expect(link_named(mail, 'Log a catch')['href']).to eq("#{site}/catches/new")
  end

  it 'omits the trip section when the only started trip was created by another member' do
    host = create(:user, display_name: 'Host Hank')
    create(:trip, users: [host, user], creator: host, name: 'Hanks secret run',
                  start_date: now - 20.days, end_date: now - 19.days)

    expect(html(mail).css('#winback-last-trip')).to be_empty
    expect(body_text(mail)).not_to include('Hanks secret run', 'Last trip')
  end

  it 'leaves out a missing measurement and the spot line of a spotless catch' do
    create(:catch, :spotless, user: user, fish: create(:fish, name: 'Bluegill'), length: nil, weight: nil,
                              caught_at: Time.zone.local(2026, 8, 1, 9))

    best = html(mail).at_css('#winback-best-catch')
    expect(best.text.squish).to include('Bluegill', 'Aug 1, 2026')
    expect(best.text).not_to include(' lb', ' in ')
    expect(best.css('#winback-best-catch-spot')).to be_empty
    expect(html(mail).css('#winback-last-trip')).to be_empty
  end

  it 'names only the member\'s own spot and never coordinates' do
    other = create(:user, display_name: 'Other Olive')
    theirs = create(:spot, :public, users: [other], name: 'secret ledge', lat: 41.123456, long: -82.654321,
                                    address: '12 Harbor Road', city: 'Sandusky', state: 'Ohio')
    mine = create(:spot, users: [user], name: 'home pond', lat: 40.987654, long: -81.456789,
                         address: '9 Mill Lane', city: 'Akron', state: 'Ohio')
    # The best catch is at another member's spot: its name must not show.
    create(:catch, user: user, spot: theirs, length: 30.0, weight: 6.0, caught_at: now - 40.days)
    create(:catch, user: user, spot: mine, length: 10.0, caught_at: now - 50.days)
    create(:catch, user: other, spot: theirs, fish: create(:fish, name: 'Muskie'), length: 50.0,
                   caught_at: now - 40.days)
    create(:trip, users: [user, other], creator: user, name: 'Crew outing',
                  start_date: now - 45.days, end_date: now - 44.days)

    raw = (mail.html_part || mail).body.decoded
    text = body_text(mail)
    expect(text).to include('Crew outing')
    expect(text).not_to include('secret ledge', 'home pond', 'Other Olive', 'Muskie')
    [theirs, mine].each do |spot|
      [spot.lat, spot.long, spot.lat.round(2), spot.long.round(2), spot.display_lat(nil), spot.display_long(nil)]
        .each { |value| expect(raw).not_to include(value.to_s) }
      [spot.address, spot.city].each { |value| expect(raw).not_to include(value) }
    end
    expect(raw).not_to match(/maps?\.|openstreetmap|leaflet|staticmap/i)
    expect(raw).not_to include(user.email)
    expect(html(mail).css('img').pluck('src')).to all(start_with('cid:'))
  end

  it 'names the best catch\'s spot when the member owns it, not when it is soft-deleted' do
    spot = create(:spot, users: [user], name: 'home pond')
    create(:catch, user: user, spot: spot, length: 30.0)

    expect(html(mail).at_css('#winback-best-catch-spot').text).to include('home pond')

    spot.update_column(:deleted_at, now - 1.day)
    expect(body_text(described_class.recap(user.id))).not_to include('home pond')
  end

  describe 'unsubscribes from the winback type', type: :request do
    def header_url(message) = message['List-Unsubscribe'].value.delete_prefix('<').delete_suffix('>')

    [true, false].each do |flag_on|
      it "carries the typed headers; a one-click POST opts out of winback only (signed_unsubscribe #{flag_on})" do
        allow(FeatureFlag).to receive(:enabled?).and_call_original
        allow(FeatureFlag).to receive(:enabled?).with(:signed_unsubscribe, anything).and_return(flag_on)
        other = create(:user)
        message = described_class.recap(user.id)

        url = header_url(message)
        query = Rack::Utils.parse_query(URI.parse(url).query)
        expect(url).to start_with("#{site}/unsubscribe?token=")
        expect(query['type']).to eq('winback')
        expect(User.find_by_token_for(:unsubscribe, query['token'])).to eq(user)
        expect(message['List-Unsubscribe-Post'].value).to eq('List-Unsubscribe=One-Click')
        expect(link_named(message, 'Unsubscribe')['href']).to eq(url)

        uri = URI.parse(url)
        post "#{uri.path}?#{uri.query}", params: { 'List-Unsubscribe' => 'One-Click' }

        expect(response).to have_http_status(:ok)
        expect(user.reload.email_opt_outs).to eq(['winback'])
        expect(user.email_enrolled).to be(true)
        expect(other.reload.email_opt_outs).to eq([])
      end
    end
  end
end
