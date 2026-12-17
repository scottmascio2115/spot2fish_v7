# frozen_string_literal: true

require 'httparty'

# The National Weather Service forecast for a position, from the free, keyless
# api.weather.gov (US and territories only, about 7 days ahead).
#
#   NwsForecast.for(lat: spot.lat, long: spot.long)
#   # => #<data NwsForecast::Result status=:ok, periods=[#<data NwsForecast::Period ...>, ...]>
#
# Privacy: the position is rounded here, to Spot::APPROX_LOCATION_PRECISION
# decimals (what a stranger already sees), before anything leaves the server,
# so no caller can send more. The forecast URL NWS answers with names a grid
# cell: it is treated as location data too and never logged.
#
# Cost and politeness: the points answer is cached 30 days and the forecast 1
# hour, and a failure is not retried for BACKOFF. A failure is never raised:
# it is an `:unavailable` result (the page shows "Forecast unavailable") and
# one log line naming the step and the HTTP status or exception class.
class NwsForecast
  DEFAULT_BASE_URL = 'https://api.weather.gov' # mirrored by config/application.rb
  USER_AGENT = 'Spot2Fish (support@spot2fish.com)' # same generic sender as the geocoder
  HEADERS = { 'User-Agent' => USER_AGENT, 'Accept' => 'application/geo+json' }.freeze
  OPEN_TIMEOUT = 2
  READ_TIMEOUT = 4

  POINTS_TTL = 30.days
  FORECAST_TTL = 1.hour
  BACKOFF = 5.minutes

  OUTSIDE_COVERAGE = :outside_coverage
  UNAVAILABLE = :unavailable
  FORECAST_PATH = '/gridpoints/'
  GUST = /gusts as high as (\d+) mph/i

  Result = Data.define(:status, :periods)
  Period = Data.define(:name, :starts_at, :ends_at, :temperature_f, :wind_speed, :wind_direction,
                       :gust_mph, :precip_pct, :short_forecast)

  # An answer that parsed but is not what NWS promises: a forecast URL off the
  # NWS host or path, a temperature not in Fahrenheit, periods not a list.
  class UnexpectedAnswer < StandardError; end

  # A step that ended without a usable answer: what to cache, for how long,
  # and what to log.
  class Outcome < StandardError
    attr_reader :value, :ttl, :status

    def initialize(value, ttl, status)
      super(value.to_s)
      @value = value
      @ttl = ttl
      @status = status
    end
  end

  # Network errors (EOFError and Net::HTTPBadResponse: a dropped or garbled
  # connection), then answers that are not the JSON NWS promises (KeyError: a
  # field missing; TypeError: the wrong shape; ArgumentError: an unreadable
  # time).
  FAILURES = [
    HTTParty::Error, Net::OpenTimeout, Net::ReadTimeout, SocketError, SystemCallError, OpenSSL::SSL::SSLError,
    EOFError, Net::HTTPBadResponse, JSON::ParserError, KeyError, TypeError, ArgumentError, UnexpectedAnswer
  ].freeze

  def self.for(lat:, long:)
    new(lat, long).result
  end

  def self.base_url
    Rails.configuration.x.nws_base_url || DEFAULT_BASE_URL
  end

  def initialize(lat, long)
    @position = [lat, long].map { |value| format('%.2f', value.to_f.round(Spot::APPROX_LOCATION_PRECISION)) }.join(',')
  end

  def result
    forecast_url = cached(['nws_points', @position], 'points') { fetch_forecast_url }
    return Result.new(status: forecast_url, periods: []) if forecast_url.is_a?(Symbol)

    periods = cached(['nws_forecast', forecast_url], 'forecast') { fetch_periods(forecast_url) }
    return Result.new(status: periods, periods: []) if periods.is_a?(Symbol)

    Result.new(status: :ok, periods: periods.map { |period| build_period(period) })
  end

  private

  # The cached answer under `key`, or the block's (with its TTL). A failure is
  # cached too, as its outcome symbol, so it is not asked again too soon.
  def cached(key, step)
    hit = Rails.cache.read(key)
    return hit unless hit.nil?

    value, ttl = yield
    Rails.cache.write(key, value, expires_in: ttl)
    value
  rescue Outcome => e
    record_failure(key, step, e)
  rescue *FAILURES => e
    record_failure(key, step, Outcome.new(UNAVAILABLE, BACKOFF, e.class.name))
  end

  def record_failure(key, step, outcome)
    Rails.logger.info({ event: 'nws_forecast', step: step, outcome: outcome.value.to_s, status: outcome.status })
    Rails.cache.write(key, outcome.value, expires_in: outcome.ttl)
    outcome.value
  end

  def fetch_forecast_url
    response = get("#{self.class.base_url}/points/#{@position}")
    raise Outcome.new(OUTSIDE_COVERAGE, POINTS_TTL, response.code) if response.code == 404

    url = properties(response).fetch('forecast')
    raise UnexpectedAnswer unless nws_forecast_url?(url)

    [url, POINTS_TTL]
  end

  def fetch_periods(url)
    response = get(url, query: { units: 'us' })
    periods = properties(response).fetch('periods')
    raise UnexpectedAnswer unless periods.is_a?(Array) && periods.all?(Hash)

    [periods.map { |period| period_values(period) }, FORECAST_TTL]
  end

  def get(url, **)
    HTTParty.get(url, headers: HEADERS, open_timeout: OPEN_TIMEOUT, read_timeout: READ_TIMEOUT,
                      follow_redirects: false, **)
  end

  # The `properties` object of a 2xx answer. Any other status is a failure;
  # so is valid JSON that is not an object (null, a number, a string), or
  # whose `properties` is missing or not an object.
  def properties(response)
    raise Outcome.new(UNAVAILABLE, BACKOFF, response.code) unless response.success?

    body = JSON.parse(response.body)
    properties = body['properties'] if body.is_a?(Hash)
    properties.is_a?(Hash) ? properties : raise(UnexpectedAnswer)
  end

  # Only a forecast URL on the configured NWS host, under /gridpoints/, is
  # followed: the points answer must not be able to send us anywhere else.
  def nws_forecast_url?(url)
    uri, base = [url.to_s, self.class.base_url].map { |value| URI.parse(value) }
    [uri.scheme, uri.host, uri.port] == [base.scheme, base.host, base.port] &&
      uri.path.to_s.start_with?(FORECAST_PATH)
  rescue URI::InvalidURIError
    false
  end

  # Plain values only (strings, integers, nil), so the cache never holds a
  # Data object. Times stay the strings NWS sent, offset included.
  def period_values(period)
    raise UnexpectedAnswer unless period.fetch('temperatureUnit') == 'F'

    {
      name: period.fetch('name'), starts_at: checked_time(period, 'startTime'),
      ends_at: checked_time(period, 'endTime'), temperature_f: period.fetch('temperature'),
      wind_speed: period.fetch('windSpeed'), wind_direction: period.fetch('windDirection'),
      gust_mph: period['detailedForecast'].to_s[GUST, 1]&.to_i,
      precip_pct: period.dig('probabilityOfPrecipitation', 'value'), short_forecast: period.fetch('shortForecast')
    }
  end

  # The time string as NWS sent it, once it is known to parse.
  def checked_time(period, key)
    Time.iso8601(period.fetch(key)).iso8601
  end

  def build_period(values)
    Period.new(**values, starts_at: Time.iso8601(values[:starts_at]), ends_at: Time.iso8601(values[:ends_at]))
  end
end
