# frozen_string_literal: true

# The Forecast card on a trip page: which trip days and spots get a National
# Weather Service forecast, and the text of each period (S2F-081).
#
#   forecast = TripForecast.new(trip)
#   forecast.window   # => :soon (fetch), :later (say when), :ended (no card)
#   forecast.entries  # => [#<data TripForecast::Entry spot=..., status=:ok, lines=[#<data Line ...>]>, ...]
#
# It covers the first MAX_SPOTS spots by name (Trip#ordered_spots); the trip
# page's spot cards use the same order.
#
# NWS forecasts about 7 days ahead, so the card only fetches for a trip under
# way or starting within today + 6. Positions go to NWS through NwsForecast,
# which rounds them to 2 decimals first; nothing here renders a position.
#
# A frame holds a Puma thread while it talks to NWS, so fetching stops once
# BUDGET_SECONDS have been spent on calls, or right after a call that came
# back unavailable after more than SLOW_FAILURE_SECONDS (NWS is down or slow:
# the next call would be too). Every spot not yet fetched is then unavailable.
class TripForecast
  MAX_SPOTS = 5
  FORECAST_DAYS = 7
  BUDGET_SECONDS = 8
  SLOW_FAILURE_SECONDS = 1
  # How often an angler's "shown" marker may be rewritten (S2F-082).
  SEEN_THROTTLE = 1.hour

  Entry = Data.define(:spot, :status, :lines)

  # One forecast period: its name ("Sunday Night") and the rest of the row
  # ("68°F · NW 10 to 15 mph · Mostly Clear"). to_s is the full row.
  Line = Data.define(:name, :details) do
    def to_s = "#{name}: #{details}"
  end

  attr_reader :trip

  # Records that `user` was shown the forecast frame, for the admin Trip
  # forecast panel (S2F-082): users.trip_forecast_seen_at, written at most once
  # per SEEN_THROTTLE and without bumping updated_at. Only
  # TripsController#forecast calls it, once the frame is going to render.
  def self.mark_shown!(user, now: Time.current)
    seen_at = user.trip_forecast_seen_at
    return if seen_at && seen_at > now - SEEN_THROTTLE

    user.update_column(:trip_forecast_seen_at, now)
  end

  def initialize(trip, today: Date.current, clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) })
    @trip = trip
    @today = today
    @clock = clock
  end

  def window
    return :ended if last_day < @today
    return :later if first_day > last_forecast_day

    :soon
  end

  # The first day the forecast reaches a :later trip.
  def available_from = first_day - (FORECAST_DAYS - 1)

  # The trip days the forecast covers.
  def days = [first_day, @today].max..[last_day, last_forecast_day].min

  def beyond_forecast? = last_day > last_forecast_day

  def spots
    @spots ||= trip.ordered_spots.limit(MAX_SPOTS).to_a
  end

  def more_spots? = trip.spots.count > MAX_SPOTS

  def entries
    @entries ||= fetch_entries
  end

  # "Saturday: 41°F · NW 10 to 15 mph, gusts to 25 mph · 20% rain · Partly Sunny"
  def line_for(period) = Line.new(name: period.name, details: details_for(period)).to_s

  # Everything after "Saturday: ", leaving out a missing gust or rain chance.
  def details_for(period)
    wind = "#{period.wind_direction} #{period.wind_speed}"
    wind += ", gusts to #{period.gust_mph} mph" if period.gust_mph
    parts = ["#{period.temperature_f}°F", wind]
    parts << "#{period.precip_pct}% rain" unless period.precip_pct.nil?
    parts << period.short_forecast
    parts.join(' · ')
  end

  private

  def first_day = trip.start_date.to_date
  def last_day = trip.end_date.to_date
  def last_forecast_day = @today + (FORECAST_DAYS - 1)

  def fetch_entries
    @spent = 0.0
    @stopped = false
    results = {}
    spots.map do |spot|
      position = position_of(spot)
      result = results[position] ||= fetch(spot) if position
      entry_for(spot, result)
    end
  end

  # One NWS answer, or nil without a call once fetching has stopped.
  def fetch(spot)
    return if @stopped || @spent >= BUDGET_SECONDS

    started = @clock.call
    result = NwsForecast.for(lat: spot.lat, long: spot.long)
    took = @clock.call - started
    @spent += took
    @stopped = true if result.status == NwsForecast::UNAVAILABLE && took > SLOW_FAILURE_SECONDS
    result
  end

  def entry_for(spot, result)
    periods = result&.status == :ok ? result.periods.select { |period| days.cover?(period.starts_at.to_date) } : []
    return Entry.new(spot: spot, status: :unavailable, lines: []) if periods.empty?

    Entry.new(spot: spot, status: :ok,
              lines: periods.map { |period| Line.new(name: period.name, details: details_for(period)) })
  end

  # The position NWS is asked for, as NwsForecast rounds it, or nil for a spot
  # without a valid one (never sent).
  def position_of(spot)
    coordinates = [spot.lat, spot.long]
    return unless coordinates.all? { |value| value.is_a?(Numeric) && value.to_f.finite? }

    coordinates.map { |value| value.to_f.round(Spot::APPROX_LOCATION_PRECISION) }
  end
end
