# frozen_string_literal: true

require 'rails_helper'

# First light, sunrise, sunset, last light and moon for a spot (S2F-220).
RSpec.describe LightTimes do
  include ActiveSupport::Testing::TimeHelpers

  let(:owner) { create(:user) }
  let(:stranger) { create(:user) }

  # The four days for an owned spot at a position, as the owner sees them.
  def days_at(lat, long, now)
    described_class.for_spot(create(:spot, users: [owner], lat: lat, long: long), owner, now: now)
  end

  # The day whose date is `date`.
  def day_at(lat, long, date)
    days_at(lat, long, date.in_time_zone('UTC') + 12.hours).find { |day| day.date == date }
  end

  def times(day) = [day.first_light, day.sunrise, day.sunset, day.last_light]

  describe '.for_spot: which days' do
    it "covers the day before to two days after the spot's own solar date, at 03:00 UTC and at 23:00 UTC" do
      christmas = Date.new(2026, 12, 25)
      minnesota = [46.87, -94.42]
      tokyo = [35.68, 139.69]

      # 9 pm on the 25th in Minnesota, then 5 pm the same day.
      expect(days_at(*minnesota, Time.utc(2026, 12, 26, 3)).map(&:date)).to eq([*(christmas - 1)..(christmas + 2)])
      expect(days_at(*minnesota, Time.utc(2026, 12, 25, 23)).map(&:date)).to eq([*(christmas - 1)..(christmas + 2)])
      # Noon on the 25th in Tokyo, then 8 am on the 26th.
      expect(days_at(*tokyo, Time.utc(2026, 12, 25, 3)).map(&:date)).to eq([*(christmas - 1)..(christmas + 2)])
      expect(days_at(*tokyo, Time.utc(2026, 12, 25, 23)).map(&:date)).to eq([*christmas..(christmas + 3)])
    end

    it "puts each day's solar noon where the phone's own today and tomorrow can be found" do
      zones = { [46.87, -94.42] => 'America/Chicago', [35.68, 139.69] => 'Asia/Tokyo',
                [1.87, -157.4] => 'Pacific/Kiritimati', [-36.85, 174.76] => 'Pacific/Auckland' }

      zones.each do |(lat, long), zone|
        (0..23).each do |hour|
          now = Time.utc(2026, 12, 25, hour, 30)
          today = now.in_time_zone(zone).to_date
          noons = days_at(lat, long, now).map { |day| day.noon.in_time_zone(zone).to_date }

          expect(noons).to include(today, today + 1), "#{zone} at #{now}"
        end
      end
    end

    it 'uses the current time unless told otherwise' do
      spot = create(:spot, users: [owner], lat: 46.87, long: -94.42)

      travel_to(Time.utc(2026, 12, 26, 3)) do
        expect(described_class.for_spot(spot, owner).second.date).to eq(Date.new(2026, 12, 25))
      end
    end
  end

  describe '.for_spot: the sun' do
    # Values as cited from NREL/TP-560-34302 (Solar Position Algorithm),
    # longitude 0, not re-read: that report cannot be reached from here.
    it 'matches the published tables' do
      [[Date.new(1994, 1, 2), 35, '07:08', '17:00'],
       [Date.new(1996, 7, 5), -35, '07:08', '17:01'],
       [Date.new(2004, 12, 4), -35, '04:39', '19:02']].each do |date, lat, sunrise, sunset|
        day = day_at(lat, 0, date)

        expect(day.sunrise).to be_within(60).of(Time.utc(date.year, date.month, date.day, *sunrise.split(':')))
        expect(day.sunset).to be_within(60).of(Time.utc(date.year, date.month, date.day, *sunset.split(':')))
      end
    end

    # Between the 90.833 and 96 degree zeniths the equinox sun drops 5.167
    # degrees, at 4 minutes a degree.
    it 'civil twilight at the equator on an equinox lasts about 21 minutes' do
      day = day_at(0, 0, Date.new(2027, 3, 20))

      expect(day.sunrise - day.first_light).to be_within(60).of(21 * 60)
      expect(day.last_light - day.sunset).to be_within(60).of(21 * 60)
    end

    it 'rounds every time to the minute, in order, with no words on an ordinary day' do
      day = day_at(46.87, -94.42, Date.new(2026, 12, 25))

      expect([day.first_light, day.sunrise, day.noon, day.sunset, day.last_light]).to eq(
        [day.first_light, day.sunrise, day.noon, day.sunset, day.last_light].sort
      )
      expect([*times(day), day.noon].map { |time| time.to_f % 60 }).to all(eq(0))
      expect(day.notes).to eq([])
    end

    it 'polar day' do
      day = day_at(71.29, -156.79, Date.new(2026, 6, 21))

      expect(times(day)).to all(be_nil)
      expect(day.notes).to eq(['Sun up all day'])
    end

    it 'polar night with twilight' do
      day = day_at(71.29, -156.79, Date.new(2026, 12, 21))

      expect([day.sunrise, day.sunset]).to eq([nil, nil])
      expect(day.first_light).to be < day.noon
      expect(day.last_light).to be > day.noon
      expect(day.notes).to eq(['Sun stays down all day'])
    end

    it 'polar night without twilight' do
      day = day_at(78.2, 15.6, Date.new(2026, 12, 21))

      expect(times(day)).to all(be_nil)
      expect(day.notes).to eq(['Sun stays down all day, no first light'])
    end

    it 'sunset but light all night' do
      day = day_at(64.84, -147.72, Date.new(2026, 6, 21))

      expect([day.first_light, day.last_light]).to eq([nil, nil])
      expect(day.sunrise).to be < day.noon
      # About 12:47 am local on the 22nd: the sunset stays with its own day.
      expect(day.sunset.in_time_zone('America/Anchorage').to_date).to eq(Date.new(2026, 6, 22))
      expect(day.notes).to eq(['Light all night'])
    end

    # The sun sits just under the horizon all day at a pole near an equinox.
    it 'down all day and light all night at a pole close to the equinox' do
      day = day_at(90, 0, Date.new(2027, 3, 15))

      expect(times(day)).to all(be_nil)
      expect(day.notes).to eq(['Sun stays down all day', 'Light all night'])
    end

    it 'the poles and both date-line longitudes never raise' do
      spot = build_stubbed(:spot, verified: true, visibility: :public_spot)
      positions = [-90, -89.99, -66.6, 0, 66.6, 89.99, 90].product([-180, 0, 180])

      positions.each do |lat, long|
        spot.assign_attributes(lat: lat, long: long)
        (0..52).each do |week|
          days = described_class.for_spot(spot, nil, now: Time.utc(2026, 1, 1, 12) + week.weeks)

          expect(days.size).to eq(4)
          days.each do |day|
            expect(times(day).compact.map(&:to_f)).to all(be_finite)
            expect(times(day).compact.any? || day.notes.any?).to be(true), "#{lat}, #{long}: nothing to show"
          end
        end
      end
    end
  end

  describe '.for_spot: the moon' do
    it "names each day's own moon and says about how much is lit" do
      days = days_at(46.87, -94.42, Time.utc(2026, 12, 25, 18))

      expect(days.map(&:moon)).to eq(days.map do |day|
        moon = MoonPhase.for(day.date)
        "#{moon.name.capitalize}, about #{moon.illumination}% lit"
      end)
      expect(days.map(&:moon)).to all(match(/\A[A-Z][a-z]+ [a-z]+, about \d+% lit\z/))
      expect(days.map(&:moon).uniq.size).to be > 1
    end
  end

  describe 'positions' do
    let(:now) { Time.utc(2026, 12, 25, 18) }

    it 'nil without a usable position, for an owner and for a non-owner' do
      unusable = [[nil, -94.42], [46.87, nil], [BigDecimal('NaN'), -94.42], [46.87, BigDecimal('NaN')],
                  [90.01, 0], [-90.01, 0], [0, 180.01], [0, -180.01], [BigDecimal('Infinity'), 0]]

      unusable.each do |lat, long|
        spot = build(:spot, users: [owner], lat: lat, long: long)

        [owner, stranger].each do |viewer|
          expect(described_class.for_spot(spot, viewer, now: now)).to be_nil
          expect(described_class.visible_to?(viewer, spot)).to be(false)
        end
      end
    end

    it 'takes the very edges of the map as usable' do
      [[90, 180], [-90, -180]].each do |lat, long|
        spot = build(:spot, users: [owner], lat: lat, long: long)

        expect(described_class.visible_to?(owner, spot)).to be(true)
        expect(described_class.for_spot(spot, owner, now: now).size).to eq(4)
      end
    end

    it 'uses the rounded position for a non-owner and the exact one for the owner, ' \
       'a shared-with angler and a verified public spot' do
      # Whole degrees, so that the rounding moves the times by minutes.
      stub_const('Spot::APPROX_LOCATION_PRECISION', 0)
      friend = create(:user)
      hole = create(:spot, :public, users: [owner], lat: 46.6, long: -94.4)
      create(:spot_share, spot: hole, user: friend)
      pier = create(:spot, :public, users: [owner], verified: true, lat: 46.6, long: -94.4)
      rounded = create(:spot, users: [owner], lat: 47, long: -94)
      exact_days = described_class.for_spot(hole, owner, now: now)
      rounded_days = described_class.for_spot(rounded, owner, now: now)

      expect(exact_days).not_to eq(rounded_days)
      expect(described_class.for_spot(hole, stranger, now: now)).to eq(rounded_days)
      expect(described_class.for_spot(hole, friend, now: now)).to eq(exact_days)
      expect(described_class.for_spot(pier, stranger, now: now)).to eq(exact_days)
    end
  end

  describe '.visible_to?' do
    let(:spot) { create(:spot, users: [owner], lat: 46.87, long: -94.42) }

    it 'is true with the flag on, and asks the flag about the viewer' do
      allow(FeatureFlag).to receive(:enabled?).with(:spot_light_times, owner).and_return(true)
      allow(FeatureFlag).to receive(:enabled?).with(:spot_light_times, stranger).and_return(false)

      expect(described_class.visible_to?(owner, spot)).to be(true)
      expect(described_class.visible_to?(stranger, spot)).to be(false)
    end
  end

  # Recording that an owner was shown the card at a spot (S2F-221).
  describe '.mark_shown!' do
    let(:now) { Time.utc(2026, 12, 25, 18) }
    let(:spot) { create(:spot, users: [owner], lat: 46.87, long: -94.42) }
    let(:row) { UserSpot.find_by!(user: owner, spot: spot) }

    around { |example| travel_to(now) { example.run } }

    def seen_at = row.reload.light_times_seen_at

    def statements(&)
      queries = []
      recorder = lambda do |*, payload|
        queries << payload[:sql] unless %w[SCHEMA TRANSACTION].include?(payload[:name])
      end
      ActiveSupport::Notifications.subscribed(recorder, 'sql.active_record', &)
      queries
    end

    it 'mark_shown! leaves updated_at alone and runs one UPDATE' do
      row.update_columns(created_at: now - 9.days, updated_at: now - 9.days)
      before = row.reload.attributes.except('light_times_seen_at')

      queries = statements { described_class.mark_shown!(owner, spot) }

      expect(queries).to contain_exactly(a_string_matching(/\AUPDATE "user_spots"/))
      expect(seen_at).to eq(now)
      expect(row.attributes.except('light_times_seen_at')).to eq(before)
    end

    it 'keeps a showing for 48 hours, then replaces it' do
      described_class.mark_shown!(owner, spot, now: now)

      described_class.mark_shown!(owner, spot, now: now + 48.hours)
      expect(seen_at).to eq(now)

      described_class.mark_shown!(owner, spot, now: now + 48.hours + 1.second)
      expect(seen_at).to eq(now + 48.hours + 1.second)
    end

    it 'asks visible_to?, and touches the database only when the card is there' do
      allow(described_class).to receive(:visible_to?).with(owner, spot).and_return(false)

      expect(statements { described_class.mark_shown!(owner, spot) }).to be_empty
      expect(seen_at).to be_nil
    end
  end
end
