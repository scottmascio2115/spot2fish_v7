# frozen_string_literal: true

require 'rails_helper'

# The "Light and moon" card on a spot's page (S2F-220), behind spot_light_times.
RSpec.describe 'Spot light and moon card', type: :request do
  include ActiveSupport::Testing::TimeHelpers

  # Noon on Christmas Day in Minnesota.
  let(:now) { Time.utc(2026, 12, 25, 18) }
  let(:owner) { create(:user) }
  let(:friend) { create(:user) }
  let(:stranger) { create(:user) }
  let(:private_spot) { create(:spot, users: [owner], lat: 46.871234, long: -94.424321) }
  let(:public_spot) { create(:spot, :public, users: [owner], lat: 46.871234, long: -94.424321) }

  around { |example| travel_to(now) { example.run } }

  def card = response.parsed_body.at_css('#light_times')

  def day_blocks = card.css('[data-light-times-target="day"]')

  def shown_days = day_blocks.reject { |day| day.key?('hidden') }

  def text(node) = node.text.squish

  def open_as(user, spot)
    sign_in user
    get spot_path(spot)
    expect(response).to have_http_status(:ok)
  end

  def flag_off!
    allow(FeatureFlag).to receive(:enabled?).and_call_original
    allow(FeatureFlag).to receive(:enabled?).with(:spot_light_times, anything).and_return(false)
  end

  it 'shows the card to an owner, a shared-with angler and a viewer of a public spot' do
    create(:spot_share, spot: private_spot, user: friend)

    [[owner, private_spot], [friend, private_spot], [stranger, public_spot]].each do |viewer, spot|
      open_as(viewer, spot)

      expect(text(card)).to include('Light and moon')
      expect(shown_days.size).to eq(2)
      shown_days.each do |day|
        expect(text(day)).to match(/First light .+ Sunrise .+ Sunset .+ Last light .+/)
        expect(text(day)).to match(/ [A-Z][a-z]+ [a-z]+, about \d+% lit\z/)
        expect(day.css('time').size).to eq(4)
      end
    end
  end

  it 'puts the card right after the spot card and before What works here' do
    open_as(owner, private_spot)

    ids = response.parsed_body.css("#spot_#{private_spot.id}, #light_times, #spot_patterns").pluck('id')
    expect(ids).to eq(["spot_#{private_spot.id}", 'light_times', 'spot_patterns'])
  end

  it 'shows nothing with spot_light_times off' do
    flag_off!
    expect(LightTimes).not_to receive(:for_spot)

    open_as(owner, private_spot)

    expect(card).to be_nil
    expect(response.body).not_to include('light-times')
    expect(response.parsed_body.at_css('#spot_patterns')).to be_present
  end

  it 'a spot with an out-of-range position opens without the card' do
    [[91, 0], [0, 181]].each do |lat, long|
      spot = create(:spot, :public, users: [owner], lat: lat, long: long)

      [owner, stranger].each do |viewer|
        open_as(viewer, spot)
        expect(card).to be_nil
      end
    end
  end

  it 'keeps the card when a bite report is refused' do
    open_as(stranger, public_spot)
    opened = text(card)

    post spot_bite_reports_path(public_spot), params: { spot_report: { note: 'no bite chosen' } }

    expect(response).to have_http_status(:unprocessable_content)
    expect(text(card)).to eq(opened)
  end

  it 'renders UTC times and says so without the script' do
    open_as(owner, private_spot)

    expect(day_blocks.size).to eq(4)
    expect(day_blocks.map { |day| day.key?('hidden') }).to eq([true, false, false, true])
    expect(shown_days.map { |day| text(day.at_css('[data-light-times-target="heading"]')) })
      .to eq(['Fri, Dec 25', 'Sat, Dec 26'])
    expect(text(card.at_css('[data-light-times-target="zone"]'))).to eq('Times are in UTC.')
    card.css('time').each do |time|
      expect(time['datetime']).to match(/\A2026-12-2\dT\d\d:\d\d:00Z\z/)
      expect(text(time)).to eq(Time.iso8601(time['datetime']).strftime('%H:%M UTC'))
    end
    day_blocks.each { |day| expect(day['data-noon']).to match(/\A2026-12-2\dT18:1\d:00Z\z/) }
  end

  it "heads the page with the spot's own date, not the server's" do
    travel_to(Time.utc(2026, 12, 26, 3))
    open_as(owner, private_spot)

    expect(shown_days.map { |day| text(day.at_css('[data-light-times-target="heading"]')) })
      .to eq(['Fri, Dec 25', 'Sat, Dec 26'])
  end

  it 'starts the script on load and again when the page becomes visible' do
    open_as(owner, private_spot)

    expect(card['data-controller']).to eq('light-times')
    expect(card['data-action']).to eq('visibilitychange@document->light-times#show')
  end

  it 'shows words, not times, for polar day and polar night' do
    [[Time.utc(2026, 6, 21, 22), 71.29, -156.79, 'Sun up all day', []],
     [Time.utc(2026, 12, 21, 22), 71.29, -156.79, 'Sun stays down all day', ['First light', 'Last light']],
     [Time.utc(2026, 12, 21, 11), 78.2, 15.6, 'Sun stays down all day, no first light', []],
     [Time.utc(2026, 6, 21, 22), 64.84, -147.72, 'Light all night', %w[Sunrise Sunset]]]
      .each do |at, lat, long, words, labels|
        travel_to(at)
        open_as(owner, create(:spot, users: [owner], lat: lat, long: long))

        shown_days.each do |day|
          expect(day.css('p').map { |line| text(line) }).to include(words)
          timed = day.css('p').select { |line| line.at_css('time') }
          expect(timed.map { |line| text(line)[/\A\D+/].strip }).to eq(labels)
          expect(text(day)).not_to match(/NaN|Infinity/)
        end
      end
  end

  # The view hands the service the viewer. Whole-degree rounding moves the
  # times by minutes; the real two decimals would mostly round away.
  it "shows a stranger the times for the rounded position, not the owner's" do
    stub_const('Spot::APPROX_LOCATION_PRECISION', 0)
    hole = create(:spot, :public, users: [owner], lat: 46.6, long: -94.4)
    rounded = create(:spot, users: [owner], lat: 47, long: -94)
    moments = lambda do |viewer, spot|
      open_as(viewer, spot)
      day_blocks.pluck('data-noon') + card.css('time').pluck('datetime')
    end

    seen_by_stranger = moments.call(stranger, hole)

    expect(seen_by_stranger.size).to eq(20)
    expect(seen_by_stranger).to eq(moments.call(owner, rounded))
    expect(seen_by_stranger).not_to eq(moments.call(owner, hole))
  end

  it 'the card holds no coordinate' do
    [[owner, private_spot], [stranger, public_spot]].each do |viewer, spot|
      open_as(viewer, spot)

      html = card.to_html
      expect(html).not_to include('46.8', '94.4', 'map')
      expect(html).not_to match(/lat|long|coord/i)
      expect(card.css('a, img, iframe, script')).to be_empty
    end
  end

  it 'logs no position' do
    public_spot
    log = StringIO.new
    logger = ActiveSupport::Logger.new(log)
    Rails.logger.broadcast_to(logger)
    begin
      open_as(stranger, public_spot)
    ensure
      Rails.logger.stop_broadcasting_to(logger)
    end

    # Rails logs how long each step took, and "46.8ms" is not a position.
    logged = log.string.gsub(/\d+\.\d+ms/, '')
    expect(logged).to include("/spots/#{public_spot.id}")
    expect(logged).not_to match(/46\.8|94\.4/)
    card.css('time').each { |time| expect(logged).not_to include(time['datetime'], time.text) }
  end

  # user_spots.light_times_seen_at, for the admin panel (S2F-221).
  describe 'recording that an owner was shown the card' do
    def seen_at(user, spot) = UserSpot.find_by!(user: user, spot: spot).light_times_seen_at

    def recorded = UserSpot.where.not(light_times_seen_at: nil).pluck(:user_id, :spot_id)

    it 'records an owner as shown at this spot only' do
      other_spot = create(:spot, users: [owner])
      private_spot.users << friend
      link = UserSpot.find_by!(user: owner, spot: private_spot)
      link.update_columns(created_at: now - 9.days, updated_at: now - 9.days)
      before = link.reload.attributes
      spot_before = private_spot.reload.attributes

      open_as(owner, private_spot)

      expect(card).to be_present
      expect(recorded).to eq([[owner.id, private_spot.id]])
      expect(seen_at(owner, other_spot)).to be_nil
      expect(link.reload.attributes).to eq(before.merge('light_times_seen_at' => now))
      expect(private_spot.reload.attributes).to eq(spot_before)

      open_as(friend, private_spot)
      expect(recorded).to contain_exactly([owner.id, private_spot.id], [friend.id, private_spot.id])
    end

    it 'does not record again within 48 hours' do
      open_as(owner, private_spot)
      first_page = text(card)
      open_as(owner, private_spot)
      expect(text(card)).to eq(first_page)

      travel_to(now + 48.hours)
      open_as(owner, private_spot)

      expect(seen_at(owner, private_spot)).to eq(now)
    end

    it 'records again after 48 hours' do
      open_as(owner, private_spot)

      travel_to(now + 48.hours + 1.second)
      open_as(owner, private_spot)

      expect(seen_at(owner, private_spot)).to eq(now + 48.hours + 1.second)
    end

    it 'records nothing with spot_light_times off' do
      flag_off!
      open_as(owner, private_spot)

      expect(recorded).to be_empty
    end

    it 'records nothing without a card' do
      spot = create(:spot, users: [owner], lat: 0, long: 181)
      open_as(owner, spot)

      expect(card).to be_nil
      expect(recorded).to be_empty
    end

    it 'records nothing for a non-owner' do
      create(:spot_share, spot: private_spot, user: friend)

      [[friend, private_spot], [stranger, public_spot]].each do |viewer, spot|
        open_as(viewer, spot)
        expect(card).to be_present
      end
      expect(recorded).to be_empty
    end

    it 'records nothing on a refused bite report' do
      sign_in owner
      post spot_bite_reports_path(private_spot), params: { spot_report: { note: 'no bite chosen' } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(card).to be_present
      expect(recorded).to be_empty
    end
  end
end
