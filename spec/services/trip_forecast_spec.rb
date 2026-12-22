# frozen_string_literal: true

require 'rails_helper'

RSpec.describe TripForecast do
  include ActiveSupport::Testing::TimeHelpers

  let(:today) { Date.new(2026, 6, 13) }
  let(:owner) { create(:user) }

  before { travel_to Time.utc(2026, 6, 13, 15, 0, 0) }

  def trip_on(first_day, last_day, spots: [])
    create(:trip, users: [owner], creator: owner,
                  start_date: Time.utc(first_day.year, first_day.month, first_day.day, 8),
                  end_date: Time.utc(last_day.year, last_day.month, last_day.day, 17)).tap do |trip|
      trip.spots << spots if spots.any?
    end
  end

  def spot_named(name, lat: 44.987654, long: -93.123456)
    create(:spot, users: [owner], name: name, lat: lat, long: long)
  end

  def period(starts_at, name: 'Saturday', gust_mph: 25, precip_pct: 20, short_forecast: 'Partly Sunny')
    starts = Time.iso8601(starts_at)
    NwsForecast::Period.new(name: name, starts_at: starts, ends_at: starts + 12.hours, temperature_f: 41,
                            wind_speed: '10 to 15 mph', wind_direction: 'NW', gust_mph: gust_mph,
                            precip_pct: precip_pct, short_forecast: short_forecast)
  end

  def ok(*periods) = NwsForecast::Result.new(status: :ok, periods: periods)
  def unavailable = NwsForecast::Result.new(status: :unavailable, periods: [])
  def outside = NwsForecast::Result.new(status: :outside_coverage, periods: [])

  # A monotonic clock that moves only when a stubbed NWS call says so.
  def fake_clock
    now = 0.0
    clock = -> { now }
    advance = ->(seconds) { now += seconds }
    [clock, advance]
  end

  describe '#line_for' do
    subject(:forecast) { described_class.new(trip_on(today, today), today: today) }

    it 'formats a period line, leaving out a missing gust or rain chance' do
      expect(forecast.line_for(period('2026-06-13T06:00:00-05:00')))
        .to eq('Saturday: 41°F · NW 10 to 15 mph, gusts to 25 mph · 20% rain · Partly Sunny')
      expect(forecast.line_for(period('2026-06-13T06:00:00-05:00', gust_mph: nil)))
        .to eq('Saturday: 41°F · NW 10 to 15 mph · 20% rain · Partly Sunny')
      expect(forecast.line_for(period('2026-06-13T06:00:00-05:00', precip_pct: nil)))
        .to eq('Saturday: 41°F · NW 10 to 15 mph, gusts to 25 mph · Partly Sunny')
      expect(forecast.line_for(period('2026-06-13T06:00:00-05:00', gust_mph: nil, precip_pct: nil)))
        .to eq('Saturday: 41°F · NW 10 to 15 mph · Partly Sunny')
    end

    it 'splits a period into its name and details, joining back to the full line' do
      full = period('2026-06-13T06:00:00-05:00', name: 'Sunday Night')
      bare = period('2026-06-13T06:00:00-05:00', gust_mph: nil, precip_pct: nil)

      expect(forecast.details_for(full)).to eq('41°F · NW 10 to 15 mph, gusts to 25 mph · 20% rain · Partly Sunny')
      expect(forecast.details_for(bare)).to eq('41°F · NW 10 to 15 mph · Partly Sunny')
      line = TripForecast::Line.new(name: 'Sunday Night', details: forecast.details_for(full))
      expect(line.to_s).to eq(forecast.line_for(full))
      expect(line.to_s).to eq('Sunday Night: 41°F · NW 10 to 15 mph, gusts to 25 mph · 20% rain · Partly Sunny')
    end

    it 'gives each entry its periods as lines with a name and details' do
      sunday_night = period('2026-06-13T18:00:00-05:00', name: 'Sunday Night')
      allow(NwsForecast).to receive(:for).and_return(ok(sunday_night))
      trip = trip_on(today, today, spots: [spot_named('Lake')])

      line = described_class.new(trip, today: today).entries.sole.lines.sole

      expect(line).to have_attributes(name: 'Sunday Night',
                                      details: '41°F · NW 10 to 15 mph, gusts to 25 mph · 20% rain · Partly Sunny')
    end

    it 'keeps a 0% rain chance, which is not a missing one' do
      expect(forecast.line_for(period('2026-06-13T06:00:00-05:00', precip_pct: 0))).to include('· 0% rain ·')
    end
  end

  describe '#window' do
    it 'window: under way, within 7 days, later, ended' do
      expect(described_class.new(trip_on(today - 2, today), today: today).window).to eq(:soon)
      expect(described_class.new(trip_on(today, today), today: today).window).to eq(:soon)
      expect(described_class.new(trip_on(today + 6, today + 9), today: today).window).to eq(:soon)
      expect(described_class.new(trip_on(today + 7, today + 8), today: today).window).to eq(:later)
      expect(described_class.new(trip_on(today - 3, today - 1), today: today).window).to eq(:ended)
    end

    it 'gives the day the forecast first reaches a later trip, 6 days before it starts' do
      forecast = described_class.new(trip_on(Date.new(2026, 12, 28), Date.new(2026, 12, 29)), today: today)

      expect(forecast.available_from).to eq(Date.new(2026, 12, 22))
    end

    it 'covers the trip days inside today through today + 6' do
      expect(described_class.new(trip_on(today - 2, today + 1), today: today).days).to eq(today..(today + 1))
      expect(described_class.new(trip_on(today + 2, today + 10), today: today).days).to eq((today + 2)..(today + 6))
    end

    it 'notes trip days beyond the forecast' do
      expect(described_class.new(trip_on(today, today + 6), today: today)).not_to be_beyond_forecast
      expect(described_class.new(trip_on(today, today + 7), today: today)).to be_beyond_forecast
    end

    it 'defaults today to the current date' do
      expect(described_class.new(trip_on(today, today)).days).to eq(today..today)
    end
  end

  describe '#spots' do
    it 'takes the first 5 spots in trip order' do
      spots = %w[Fox Bass Echo Alpha Delta Cedar].map { |name| spot_named(name) }
      twin = spot_named('Alpha')
      trip = trip_on(today, today)
      # Added in an order that is neither name nor id order.
      [twin, spots[2], spots[0], spots[5], spots[3], spots[1], spots[4]].each { |spot| trip.spots << spot }
      forecast = described_class.new(trip.reload, today: today)

      expect(forecast.spots.map(&:id)).to eq([twin, spots[2], spots[0], spots[5], spots[3]].map(&:id))
      expect(forecast.spots.map(&:name)).to eq(%w[Alpha Echo Fox Cedar Alpha])
      expect(forecast).to be_more_spots
    end

    it 'has no more spots with 5 or fewer' do
      spots = %w[A B C D E].map { |name| spot_named(name) }

      expect(described_class.new(trip_on(today, today, spots: spots), today: today)).not_to be_more_spots
    end
  end

  describe '#entries' do
    let(:saturday) { period('2026-06-13T06:00:00-05:00') }
    let(:saturday_night) { period('2026-06-13T18:00:00-05:00', name: 'Saturday Night') }
    let(:sunday) { period('2026-06-14T06:00:00-05:00', name: 'Sunday') }

    it 'keeps only periods starting on a trip day in the spot\'s local time' do
      # 2026-06-13T20:00-05:00 is already the 14th in UTC, but the 13th at the spot.
      late_saturday = period('2026-06-13T20:00:00-05:00', name: 'Saturday Late')
      allow(NwsForecast).to receive(:for).and_return(ok(saturday, late_saturday, sunday))
      forecast = described_class.new(trip_on(today, today, spots: [spot_named('Lake')]), today: today)

      entry = forecast.entries.sole
      expect(entry.status).to eq(:ok)
      expect(entry.lines.map(&:to_s)).to eq([forecast.line_for(saturday), forecast.line_for(late_saturday)])
    end

    it 'keeps a period that starts the evening before in UTC but on a trip day at the spot' do
      # 2026-06-14T01:00+10:00 is still the 13th in UTC, but the 14th at the spot.
      early = period('2026-06-14T01:00:00+10:00', name: 'Early Sunday')
      allow(NwsForecast).to receive(:for).and_return(ok(early))
      forecast = described_class.new(trip_on(today + 1, today + 1, spots: [spot_named('Lake')]), today: today)

      expect(forecast.entries.sole.lines.map(&:to_s)).to eq([forecast.line_for(early)])
    end

    it 'drops a period that starts the day before the trip at the spot, though it is a trip day in UTC' do
      # 2026-06-13T20:00-05:00 is the 14th (the trip day) in UTC, but still the 13th at the spot.
      eve = period('2026-06-13T20:00:00-05:00', name: 'Saturday Night')
      allow(NwsForecast).to receive(:for).and_return(ok(saturday, eve, sunday))
      forecast = described_class.new(trip_on(today + 1, today + 1, spots: [spot_named('Lake')]), today: today)

      expect(forecast.entries.sole.lines.map(&:to_s)).to eq([forecast.line_for(sunday)])
    end

    it 'drops periods past today + 6 on a long trip' do
      week_out = period('2026-06-19T06:00:00-05:00', name: 'Friday')
      too_far = period('2026-06-20T06:00:00-05:00', name: 'Saturday Week')
      allow(NwsForecast).to receive(:for).and_return(ok(week_out, too_far))
      forecast = described_class.new(trip_on(today, today + 10, spots: [spot_named('Lake')]), today: today)

      expect(forecast.entries.sole.lines.map(&:to_s)).to eq([forecast.line_for(week_out)])
    end

    it 'still makes a call when just under 8 seconds have been spent' do
      clock, advance = fake_clock
      spots = (1..3).map { |n| spot_named("Spot #{n}", lat: 40 + n) }
      answers = [[3.99, ok(saturday)], [3.99, ok(saturday)], [0.1, ok(saturday)]]
      allow(NwsForecast).to receive(:for) do
        seconds, answer = answers.shift
        advance.call(seconds)
        answer
      end
      forecast = described_class.new(trip_on(today, today, spots: spots), today: today, clock: clock)

      expect(forecast.entries.map(&:status)).to eq(%i[ok ok ok])
      expect(NwsForecast).to have_received(:for).exactly(3).times
    end

    it 'asks NWS with the spot position and keeps the spot with its entry' do
      spot = spot_named('Lake', lat: 28.512345, long: -81.412345)
      allow(NwsForecast).to receive(:for).and_return(ok(saturday))
      forecast = described_class.new(trip_on(today, today, spots: [spot]), today: today)

      expect(forecast.entries.sole.spot).to eq(spot)
      expect(NwsForecast).to have_received(:for).with(lat: spot.lat, long: spot.long).once
    end

    it 'shows an :ok answer with no periods on the trip days as unavailable' do
      allow(NwsForecast).to receive(:for).and_return(ok(sunday))
      forecast = described_class.new(trip_on(today, today, spots: [spot_named('Lake')]), today: today)

      expect(forecast.entries.sole).to have_attributes(status: :unavailable, lines: [])
    end

    it 'marks an outside-coverage or unavailable spot unavailable and still fetches the rest' do
      spots = [spot_named('A', lat: -33.86, long: 151.21), spot_named('B', lat: 10), spot_named('C')]
      allow(NwsForecast).to receive(:for).with(lat: spots[0].lat, long: anything).and_return(outside)
      allow(NwsForecast).to receive(:for).with(lat: spots[1].lat, long: anything).and_return(unavailable)
      allow(NwsForecast).to receive(:for).with(lat: spots[2].lat, long: anything).and_return(ok(saturday))
      forecast = described_class.new(trip_on(today, today, spots: spots), today: today)

      expect(forecast.entries.map(&:status)).to eq(%i[unavailable unavailable ok])
    end

    it 'asks NWS once for spots that round to the same position' do
      spots = [spot_named('A', lat: 44.987654, long: -93.123456), spot_named('B', lat: 44.991, long: -93.119),
               spot_named('C', lat: 45.5, long: -93.1)]
      allow(NwsForecast).to receive(:for).and_return(ok(saturday))
      forecast = described_class.new(trip_on(today, today, spots: spots), today: today)

      expect(forecast.entries.map(&:status)).to eq(%i[ok ok ok])
      expect(NwsForecast).to have_received(:for).twice
    end

    # The spots table's numeric columns refuse NaN, Infinity and NULL, so the
    # rows are built in memory: the guard is for a position that ever slips by.
    it 'skips a spot without a valid position, without a call' do
      invalid = [build_stubbed(:spot, name: 'NaN', lat: BigDecimal('NaN')),
                 build_stubbed(:spot, name: 'Inf', long: BigDecimal('-Infinity')),
                 build_stubbed(:spot, name: 'Nil', lat: nil)]
      valid = build_stubbed(:spot, name: 'Lake', lat: 44.99, long: -93.12)
      allow(NwsForecast).to receive(:for).and_return(ok(saturday))
      forecast = described_class.new(trip_on(today, today), today: today)
      allow(forecast).to receive(:spots).and_return(invalid + [valid])

      expect(forecast.entries.map(&:status)).to eq(%i[unavailable unavailable unavailable ok])
      expect(NwsForecast).to have_received(:for).once.with(lat: valid.lat, long: valid.long)
    end

    it 'stops calling NWS after the 8-second budget and marks the rest unavailable' do
      clock, advance = fake_clock
      spots = (1..5).map { |n| spot_named("Spot #{n}", lat: 40 + n) }
      # Each call is slow (3 s) but succeeds, so only the budget stops the loop:
      # 3 + 3 = 6 s, then 9 s after the third, which spends the budget.
      allow(NwsForecast).to receive(:for) { advance.call(3) && ok(saturday) }
      forecast = described_class.new(trip_on(today, today, spots: spots), today: today, clock: clock)

      expect(forecast.entries.map(&:status)).to eq(%i[ok ok ok unavailable unavailable])
      expect(NwsForecast).to have_received(:for).exactly(3).times
    end

    it 'stops at exactly 8 seconds spent, not after' do
      clock, advance = fake_clock
      spots = (1..3).map { |n| spot_named("Spot #{n}", lat: 40 + n) }
      allow(NwsForecast).to receive(:for) { advance.call(4) && ok(saturday) }
      forecast = described_class.new(trip_on(today, today, spots: spots), today: today, clock: clock)

      expect(forecast.entries.map(&:status)).to eq(%i[ok ok unavailable])
    end

    it 'stops calling NWS after a spot is unavailable after more than 1 second and marks the rest unavailable' do
      clock, advance = fake_clock
      spots = (1..4).map { |n| spot_named("Spot #{n}", lat: 40 + n) }
      answers = [[0.1, ok(saturday)], [1.01, unavailable], [0.1, ok(saturday)], [0.1, ok(saturday)]]
      allow(NwsForecast).to receive(:for) do
        seconds, answer = answers.shift
        advance.call(seconds)
        answer
      end
      forecast = described_class.new(trip_on(today, today, spots: spots), today: today, clock: clock)

      expect(forecast.entries.map(&:status)).to eq(%i[ok unavailable unavailable unavailable])
      expect(NwsForecast).to have_received(:for).twice
    end

    it 'keeps fetching after a fast unavailable or an outside-coverage spot' do
      clock, advance = fake_clock
      spots = (1..4).map { |n| spot_named("Spot #{n}", lat: 40 + n) }
      # Exactly 1 s is not "more than 1 second"; a slow outside-coverage does not stop the loop either.
      answers = [[1.0, unavailable], [0.2, unavailable], [2.0, outside], [0.1, ok(saturday)]]
      allow(NwsForecast).to receive(:for) do
        seconds, answer = answers.shift
        advance.call(seconds)
        answer
      end
      forecast = described_class.new(trip_on(today, today, spots: spots), today: today, clock: clock)

      expect(forecast.entries.map(&:status)).to eq(%i[unavailable unavailable unavailable ok])
      expect(NwsForecast).to have_received(:for).exactly(4).times
    end

    it 'times calls with the monotonic clock by default' do
      allow(Process).to receive(:clock_gettime).and_call_original
      allow(NwsForecast).to receive(:for).and_return(ok(saturday))

      described_class.new(trip_on(today, today, spots: [spot_named('Lake')]), today: today).entries

      expect(Process).to have_received(:clock_gettime).with(Process::CLOCK_MONOTONIC).at_least(:twice)
    end

    it 'fetches once however often entries is read' do
      allow(NwsForecast).to receive(:for).and_return(ok(saturday))
      forecast = described_class.new(trip_on(today, today, spots: [spot_named('Lake')]), today: today)

      2.times { forecast.entries }

      expect(NwsForecast).to have_received(:for).once
    end
  end

  # The admin Trip forecast panel's marker (S2F-082).
  describe '.mark_shown!' do
    let(:now) { Time.zone.local(2026, 6, 13, 10) }
    let(:angler) { create(:user, updated_at: now - 3.days) }

    def seen_at = angler.reload.trip_forecast_seen_at

    it 'mark_shown! writes seen_at at most hourly without touching updated_at' do
      updated_at = angler.updated_at

      described_class.mark_shown!(angler, now: now)
      expect(seen_at).to eq(now)

      described_class.mark_shown!(angler, now: now + 59.minutes)
      expect(seen_at).to eq(now)

      described_class.mark_shown!(angler, now: now + 1.hour)
      expect(seen_at).to eq(now + 1.hour)

      described_class.mark_shown!(angler, now: now + 2.hours + 1.second)
      expect(seen_at).to eq(now + 2.hours + 1.second)
      expect(angler.reload.updated_at).to eq(updated_at)
    end

    it 'mark_shown! writes nothing within the hour, to the database or the record' do
      angler.update_column(:trip_forecast_seen_at, now - 59.minutes)

      statements = []
      collect = ->(*, payload) { statements << payload[:sql] }
      ActiveSupport::Notifications.subscribed(collect, 'sql.active_record') do
        described_class.mark_shown!(angler, now: now)
      end

      expect(statements.grep(/UPDATE/i)).to be_empty
      expect(seen_at).to eq(now - 59.minutes)
    end

    it 'mark_shown! defaults to the current time' do
      described_class.mark_shown!(angler)

      expect(seen_at).to eq(Time.current)
    end

    it 'mark_shown! has an hourly throttle' do
      expect(described_class::SEEN_THROTTLE).to eq(1.hour)
    end
  end
end
