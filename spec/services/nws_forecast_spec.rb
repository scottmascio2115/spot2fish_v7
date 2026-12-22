# frozen_string_literal: true

require 'rails_helper'

RSpec.describe NwsForecast, :nws_stub do
  include ActiveSupport::Testing::TimeHelpers

  # A full-precision position that rounds to NwsStub::POSITION (44.99,-93.12).
  let(:lat) { 44.987654 }
  let(:long) { -93.123456 }

  before { travel_to Time.utc(2026, 6, 12, 15, 0, 0) }

  def forecast(at_lat = lat, at_long = long)
    described_class.for(lat: at_lat, long: at_long)
  end

  def stub_success
    stub_nws_points
    stub_nws_forecast
  end

  describe 'the request that leaves the server' do
    it 'rounds the position to 2 decimals before it leaves the server' do
      stub_success

      forecast

      expect(a_request(:get, nws_points_url('44.99,-93.12'))).to have_been_made.once
      expect(a_request(:get, %r{/points/44\.98})).not_to have_been_made
      expect(a_request(:get, /987654|123456/)).not_to have_been_made
    end

    it 'always formats two decimals, never fewer or more' do
      stub_nws_points('45.10,-93.00')
      stub_nws_forecast

      forecast(45.1, -93)

      expect(a_request(:get, nws_points_url('45.10,-93.00'))).to have_been_made.once
    end

    it 'accepts the position as strings or BigDecimals, as a Spot column gives it' do
      stub_success

      expect(forecast('44.987654', BigDecimal('-93.123456')).status).to eq(:ok)
    end

    it 'sends the generic User-Agent and geo+json Accept header' do
      stub_success

      forecast

      expected = { 'User-Agent' => 'Spot2Fish (support@spot2fish.com)', 'Accept' => 'application/geo+json' }
      expect(a_request(:get, nws_points_url).with(headers: expected)).to have_been_made.once
      expect(a_request(:get, nws_forecast_url).with(headers: expected)).to have_been_made.once
      expect(described_class::USER_AGENT).to eq('Spot2Fish (support@spot2fish.com)')
    end

    it 'follows the forecast URL from the points answer' do
      other = "#{NwsStub::BASE_URL}/gridpoints/DLH/12,34/forecast"
      stub_nws_points(body: nws_points_naming(other))
      stub_nws_forecast(other)

      expect(forecast.status).to eq(:ok)
      expect(a_request(:get, "#{other}?units=us")).to have_been_made.once
    end
  end

  describe 'the answer' do
    it 'returns the periods with temperature, wind, gust, rain chance and short forecast' do
      stub_success

      result = forecast

      expect(result).to be_a(NwsForecast::Result)
      expect(result.status).to eq(:ok)
      expect(result.periods.map(&:name)).to eq(['Saturday', 'Saturday Night', 'Sunday', 'Sunday Night'])
      expect(result.periods.first).to have_attributes(
        name: 'Saturday', temperature_f: 72, wind_speed: '10 to 15 mph', wind_direction: 'NW',
        gust_mph: 25, precip_pct: 20, short_forecast: 'Partly Sunny'
      )
    end

    it 'keeps the start and end time with the offset NWS gives' do
      stub_success

      period = forecast.periods.first

      expect(period.starts_at).to eq(Time.iso8601('2026-06-13T06:00:00-05:00'))
      expect(period.ends_at).to eq(Time.iso8601('2026-06-13T18:00:00-05:00'))
      expect(period.starts_at.utc_offset).to eq(-5 * 3600)
    end

    it 'reads the gust from the detailed forecast text' do
      stub_success

      expect(forecast.periods.map(&:gust_mph)).to eq([25, nil, 30, nil])
    end

    it 'leaves the gust nil when the text names none' do
      stub_success

      expect(forecast.periods.second.gust_mph).to be_nil
    end

    it 'keeps a null rain chance as nil' do
      stub_success

      expect(forecast.periods.map(&:precip_pct)).to eq([20, nil, 60, 0])
    end

    it 'does not keep the detailed forecast text' do
      stub_success

      expect(NwsForecast::Period.members).not_to include(:detailed_forecast)
    end

    it 'is immutable' do
      stub_success

      result = forecast

      expect(result).to be_frozen
      expect(result.periods.first).to be_frozen
    end

    it 'returns unavailable when a temperature is not in Fahrenheit' do
      stub_nws_points
      body = JSON.parse(nws_fixture('forecast'))
      body['properties']['periods'][1]['temperatureUnit'] = 'C'
      stub_nws_forecast(body: body.to_json)

      expect(forecast).to have_attributes(status: :unavailable, periods: [])
    end
  end

  describe 'outside coverage' do
    it 'returns outside_coverage on a 404 from points and does not ask again for 30 days' do
      stub_nws_points(status: 404, body: { title: 'Data Unavailable For Requested Point' }.to_json)

      expect(forecast).to have_attributes(status: :outside_coverage, periods: [])

      travel 30.days - 1.minute
      expect(forecast.status).to eq(:outside_coverage)
      expect(a_request(:get, nws_points_url)).to have_been_made.once

      travel 2.minutes
      forecast
      expect(a_request(:get, nws_points_url)).to have_been_made.twice
    end
  end

  describe 'failures' do
    it 'returns unavailable on a timeout' do
      stub_request(:get, nws_points_url).to_timeout

      expect(forecast).to have_attributes(status: :unavailable, periods: [])
    end

    it 'returns unavailable when the forecast request times out' do
      stub_nws_points
      stub_request(:get, nws_forecast_url).to_raise(Net::ReadTimeout)

      expect(forecast).to have_attributes(status: :unavailable, periods: [])
    end

    [SocketError, Errno::ECONNREFUSED, OpenSSL::SSL::SSLError, HTTParty::Error].each do |error|
      it "returns unavailable on #{error}" do
        stub_request(:get, nws_points_url).to_raise(error)

        expect(forecast).to have_attributes(status: :unavailable, periods: [])
      end
    end

    it 'returns unavailable on 429, 500 and 503' do
      [429, 500, 503].each_with_index do |status, index|
        stub_request(:get, nws_points_url(format('44.%02d,-93.12', index))).to_return(status: status)

        expect(forecast(44 + (index / 100.0), long).status).to eq(:unavailable)
      end
      [429, 500, 503].each do |status|
        url = "#{NwsStub::BASE_URL}/gridpoints/MPX/#{status},1/forecast"
        stub_nws_points('45.00,-93.12', body: nws_points_naming(url))
        stub_nws_forecast(url, status: status)

        expect(forecast(45, long).status).to eq(:unavailable)
        Rails.cache.clear
      end
    end

    it 'does not follow a redirect' do
      stub_request(:get, nws_points_url)
        .to_return(status: 301, headers: { 'Location' => 'https://elsewhere.example.test/points/44.99,-93.12' })

      expect(forecast.status).to eq(:unavailable)
      expect(a_request(:get, /elsewhere/)).not_to have_been_made
    end

    it 'returns unavailable on a 404 from the forecast URL, without calling it outside coverage' do
      stub_nws_points
      stub_nws_forecast(status: 404)

      expect(forecast).to have_attributes(status: :unavailable, periods: [])
    end

    it 'returns unavailable on malformed JSON' do
      stub_nws_points(body: '<html>not json</html>')

      expect(forecast).to have_attributes(status: :unavailable, periods: [])

      Rails.cache.clear
      stub_nws_points
      stub_nws_forecast(body: '{"properties": ')
      expect(forecast).to have_attributes(status: :unavailable, periods: [])
    end

    it 'returns unavailable when an expected field is missing' do
      stub_nws_points(body: { properties: {} }.to_json)
      expect(forecast.status).to eq(:unavailable)

      Rails.cache.clear
      stub_nws_points(body: '[]')
      expect(forecast.status).to eq(:unavailable)

      Rails.cache.clear
      stub_nws_points
      stub_nws_forecast(body: { properties: { periods: [{ name: 'Saturday' }] } }.to_json)
      expect(forecast.status).to eq(:unavailable)

      Rails.cache.clear
      stub_nws_points
      stub_nws_forecast(body: { properties: { periods: nil } }.to_json)
      expect(forecast.status).to eq(:unavailable)
    end

    describe 'a body that is valid JSON but not an object' do
      before { allow(Rails.logger).to receive(:info) }

      non_objects = {
        'null' => 'null', 'a number' => '42', 'a string' => '"x"',
        'null properties' => '{"properties": null}', 'string properties' => '{"properties": "x"}',
        'number properties' => '{"properties": 7}'
      }

      non_objects.each do |label, body|
        it "returns unavailable for #{label} from points and logs the points step once" do
          stub_nws_points(body: body)

          expect { forecast }.not_to raise_error
          expect(forecast).to have_attributes(status: :unavailable, periods: [])
          expect(Rails.logger).to have_received(:info)
            .with({ event: 'nws_forecast', step: 'points', outcome: 'unavailable',
                    status: 'NwsForecast::UnexpectedAnswer' }).once
          expect(a_request(:get, /units=us/)).not_to have_been_made
        end

        it "returns unavailable for #{label} from the forecast URL and logs the forecast step once" do
          stub_nws_points
          stub_nws_forecast(body: body)

          expect { forecast }.not_to raise_error
          expect(forecast).to have_attributes(status: :unavailable, periods: [])
          expect(Rails.logger).to have_received(:info)
            .with({ event: 'nws_forecast', step: 'forecast', outcome: 'unavailable',
                    status: 'NwsForecast::UnexpectedAnswer' }).once
        end
      end
    end

    [EOFError, Net::HTTPBadResponse].each do |error|
      it "returns unavailable on #{error} (a dropped or garbled connection) and logs its class" do
        allow(Rails.logger).to receive(:info)
        stub_request(:get, nws_points_url).to_raise(error)

        expect(forecast).to have_attributes(status: :unavailable, periods: [])
        expect(Rails.logger).to have_received(:info)
          .with({ event: 'nws_forecast', step: 'points', outcome: 'unavailable', status: error.name }).once
      end
    end

    it 'returns unavailable when a period time is unreadable' do
      stub_nws_points
      body = JSON.parse(nws_fixture('forecast'))
      body['properties']['periods'][2]['startTime'] = 'Saturday morning'
      stub_nws_forecast(body: body.to_json)

      expect(forecast).to have_attributes(status: :unavailable, periods: [])
    end

    it 'refuses a forecast URL on another host or path' do
      [
        'https://evil.example.test/gridpoints/MPX/107,69/forecast',
        'http://nws.example.test/gridpoints/MPX/107,69/forecast',
        'https://nws.example.test:8443/gridpoints/MPX/107,69/forecast',
        'https://nws.example.test/points/44.99,-93.12',
        'https://nws.example.test/gridpointsX/MPX/107,69/forecast',
        '/gridpoints/MPX/107,69/forecast',
        'not a url at all',
        nil
      ].each do |url|
        Rails.cache.clear
        stub_nws_points(body: nws_points_naming(url))

        expect(forecast).to have_attributes(status: :unavailable, periods: [])
      end
      expect(a_request(:get, /units=us/)).not_to have_been_made
      expect(a_request(:get, /evil/)).not_to have_been_made
    end

    it 'backs off for 5 minutes after a failure' do
      expect(NwsForecast::BACKOFF).to eq(5.minutes)
      stub_request(:get, nws_points_url).to_return(status: 503)

      forecast
      travel 5.minutes - 1.second
      expect(forecast.status).to eq(:unavailable)
      expect(a_request(:get, nws_points_url)).to have_been_made.once

      travel 2.seconds
      stub_success
      expect(forecast.status).to eq(:ok)
      expect(a_request(:get, nws_points_url)).to have_been_made.twice
    end

    it 'backs off the forecast URL for 5 minutes after it fails, without asking for the points again' do
      stub_nws_points
      stub_nws_forecast(status: 500)

      forecast
      travel 5.minutes - 1.second
      expect(forecast.status).to eq(:unavailable)
      expect(a_request(:get, nws_forecast_url)).to have_been_made.once

      travel 2.seconds
      stub_nws_forecast
      expect(forecast.status).to eq(:ok)
      expect(a_request(:get, nws_forecast_url)).to have_been_made.twice
      expect(a_request(:get, nws_points_url)).to have_been_made.once
    end

    it 'never raises, and never reports to Sentry' do
      allow(Sentry).to receive(:capture_exception)
      allow(Sentry).to receive(:capture_message)
      stub_request(:get, nws_points_url).to_raise(Errno::ECONNRESET)

      expect { forecast }.not_to raise_error
      expect(Sentry).not_to have_received(:capture_exception)
      expect(Sentry).not_to have_received(:capture_message)
    end

    describe 'the log line' do
      before { allow(Rails.logger).to receive(:info) }

      it 'logs the step and status without coordinates' do
        stub_nws_points
        stub_nws_forecast(status: 503)

        forecast

        expect(Rails.logger).to have_received(:info)
          .with({ event: 'nws_forecast', step: 'forecast', outcome: 'unavailable', status: 503 }).once
        logged = []
        expect(Rails.logger).to have_received(:info).at_least(:once) { |entry| logged << entry.inspect }
        expect(logged.join).not_to match(/44\.9|93\.1|gridpoints|MPX|107|69|nws\.example/)
      end

      it 'names the exception class, not its message, for a network failure' do
        stub_request(:get, nws_points_url).to_raise(Net::OpenTimeout.new('https://nws.example.test/points/44.99,-93.12'))

        forecast

        expect(Rails.logger).to have_received(:info)
          .with({ event: 'nws_forecast', step: 'points', outcome: 'unavailable', status: 'Net::OpenTimeout' }).once
      end

      it 'logs outside coverage as its own outcome' do
        stub_nws_points(status: 404)

        forecast

        expect(Rails.logger).to have_received(:info)
          .with({ event: 'nws_forecast', step: 'points', outcome: 'outside_coverage', status: 404 }).once
      end

      it 'names the parser error class for a body that is not JSON' do
        stub_nws_points(body: 'nope')

        forecast

        expect(Rails.logger).to have_received(:info)
          .with({ event: 'nws_forecast', step: 'points', outcome: 'unavailable', status: 'JSON::ParserError' }).once
      end

      it 'writes nothing on success' do
        stub_success

        forecast

        expect(Rails.logger).not_to have_received(:info).with(hash_including(event: 'nws_forecast'))
      end
    end
  end

  describe 'caching' do
    it 'serves a repeat within the hour from cache' do
      stub_success

      first = forecast
      travel 59.minutes
      second = forecast

      expect(second).to eq(first)
      expect(second.periods.first.starts_at.utc_offset).to eq(-5 * 3600)
      expect(a_request(:get, nws_points_url)).to have_been_made.once
      expect(a_request(:get, nws_forecast_url)).to have_been_made.once
    end

    it 're-fetches the forecast after an hour but not the points' do
      stub_success

      forecast
      travel 61.minutes
      expect(forecast.status).to eq(:ok)

      expect(a_request(:get, nws_points_url)).to have_been_made.once
      expect(a_request(:get, nws_forecast_url)).to have_been_made.twice
    end

    it 'keeps the points answer for 30 days' do
      stub_success

      forecast
      travel 30.days - 1.minute
      forecast
      expect(a_request(:get, nws_points_url)).to have_been_made.once

      travel 2.minutes
      forecast
      expect(a_request(:get, nws_points_url)).to have_been_made.twice
    end

    it 'two spots in the same rounded square share one request' do
      stub_success

      a = forecast(44.987654, -93.123456)
      b = forecast(44.991, -93.1249)

      expect(b).to eq(a)
      expect(a_request(:get, nws_points_url)).to have_been_made.once
      expect(a_request(:get, nws_forecast_url)).to have_been_made.once
    end

    it 'stores only plain values in the cache, never Data objects' do
      stub_success
      written = []
      allow(Rails.cache).to receive(:write).and_wrap_original do |original, key, value, **options|
        written << value
        original.call(key, value, **options)
      end

      forecast

      expect(written).to eq([NwsStub::FORECAST_URL, written.last])
      expect(written.last).to all(be_a(Hash))
      expect(written.last.flat_map(&:values)).to all(be_a(String).or(be_a(Integer)).or(be_nil))
    end

    it 'uses the documented cache keys' do
      stub_success

      forecast

      expect(Rails.cache.read(['nws_points', '44.99,-93.12'])).to eq(NwsStub::FORECAST_URL)
      expect(Rails.cache.read(['nws_forecast', NwsStub::FORECAST_URL])).to be_an(Array)
    end
  end

  describe 'base URL' do
    it 'uses the .test base URL in the test environment' do
      expect(Rails.configuration.x.nws_base_url).to eq('https://nws.example.test')
      expect(described_class.base_url).to eq('https://nws.example.test')
    end

    it 'defaults to https://api.weather.gov' do
      expect(described_class::DEFAULT_BASE_URL).to eq('https://api.weather.gov')
      expect(Rails.root.join('config/application.rb').read)
        .to include("config.x.nws_base_url = '#{described_class::DEFAULT_BASE_URL}'")
    end

    it 'falls back to the default when the config is not set' do
      allow(Rails.configuration.x).to receive(:nws_base_url).and_return(nil)

      expect(described_class.base_url).to eq('https://api.weather.gov')
    end
  end

  describe 'QA: edges the examples above do not reach' do
    it 'rounds across a whole degree and keeps two decimals (44.996,-93.1251 -> 45.00,-93.13)' do
      stub_nws_points('45.00,-93.13')
      stub_nws_forecast

      expect(forecast(44.996, -93.1251).status).to eq(:ok)
      expect(a_request(:get, nws_points_url('45.00,-93.13'))).to have_been_made.once
      expect(a_request(:get, /44\.99|93\.12/)).not_to have_been_made
    end

    it 'keeps neighbouring rounded squares apart: their own request, cache entry and forecast' do
      other = "#{NwsStub::BASE_URL}/gridpoints/MPX/106,69/forecast"
      stub_success
      stub_nws_points('44.98,-93.12', body: nws_points_naming(other))
      body = JSON.parse(nws_fixture('forecast'))
      body['properties']['periods'].each { |period| period['temperature'] = 40 }
      stub_nws_forecast(other, body: body.to_json)

      near = forecast(44.987654, -93.123456)
      next_square = forecast(44.981, -93.123456)

      expect(near.periods.first.temperature_f).to eq(72)
      expect(next_square.periods.first.temperature_f).to eq(40)
      expect(a_request(:get, nws_points_url)).to have_been_made.once
      expect(a_request(:get, nws_points_url('44.98,-93.12'))).to have_been_made.once
      expect(a_request(:get, nws_forecast_url(other))).to have_been_made.once
    end

    it 'refuses a forecast URL that only looks like the NWS host' do
      [
        'https://nws.example.test@evil.example.test/gridpoints/MPX/107,69/forecast',
        'https://nws.example.test.evil.example/gridpoints/MPX/107,69/forecast',
        '//evil.example.test/gridpoints/MPX/107,69/forecast'
      ].each do |url|
        Rails.cache.clear
        stub_nws_points(body: nws_points_naming(url))

        expect(forecast).to have_attributes(status: :unavailable, periods: [])
      end
      expect(a_request(:get, /evil/)).not_to have_been_made
    end

    it 'asks with the 2 s connect and 4 s read timeouts and never follows a redirect' do
      allow(HTTParty).to receive(:get).and_call_original
      stub_success

      forecast

      options = { open_timeout: 2, read_timeout: 4, follow_redirects: false }
      expect(HTTParty).to have_received(:get).with(nws_points_url, hash_including(options)).once
      expect(HTTParty).to have_received(:get)
        .with(NwsStub::FORECAST_URL, hash_including(options.merge(query: { units: 'us' }))).once
    end

    describe 'a forecast whose periods are the wrong shape' do
      before { allow(Rails.logger).to receive(:info) }

      {
        'a null period' => [nil], 'a number period' => [1], 'a string period' => ['Saturday'],
        'a number rain chance' => :number_rain, 'a string rain chance' => :string_rain,
        'a null start time' => :null_time, 'a number start time' => :number_time
      }.each do |label, shape|
        it "returns unavailable for #{label}, never raises, and logs the forecast step once" do
          stub_nws_points
          body = JSON.parse(nws_fixture('forecast'))
          period = body['properties']['periods'].first
          case shape
          when :number_rain then period['probabilityOfPrecipitation'] = 20
          when :string_rain then period['probabilityOfPrecipitation'] = '20%'
          when :null_time then period['startTime'] = nil
          when :number_time then period['startTime'] = 1_781_000_000
          else body['properties']['periods'] = shape
          end
          stub_nws_forecast(body: body.to_json)

          expect { forecast }.not_to raise_error
          expect(forecast).to have_attributes(status: :unavailable, periods: [])
          expect(Rails.logger).to have_received(:info)
            .with(hash_including(event: 'nws_forecast', step: 'forecast', outcome: 'unavailable')).once
        end
      end
    end

    it 'reads the gust whatever its case, and leaves it nil when the detailed text is missing or phrased otherwise' do
      stub_nws_points
      body = JSON.parse(nws_fixture('forecast'))
      periods = body['properties']['periods']
      periods[0]['detailedForecast'] = 'Windy. North wind 20 to 25 mph, With Gusts As High As 40 MPH.'
      periods[1].delete('detailedForecast')
      periods[2]['detailedForecast'] = nil
      periods[3]['detailedForecast'] = 'Breezy, gusts up to 30 mph.'
      stub_nws_forecast(body: body.to_json)

      expect(forecast.periods.map(&:gust_mph)).to eq([40, nil, nil, nil])
    end

    it 'logs a points failure once, without the coordinates its exception message carries' do
      allow(Rails.logger).to receive(:info)
      stub_request(:get, nws_points_url)
        .to_raise(SocketError.new('getaddrinfo: nws.example.test/points/44.99,-93.12 44.987654'))

      forecast
      travel 1.minute
      forecast

      expect(Rails.logger).to have_received(:info)
        .with({ event: 'nws_forecast', step: 'points', outcome: 'unavailable', status: 'SocketError' }).once
      logged = []
      expect(Rails.logger).to have_received(:info).at_least(:once) { |entry| logged << entry.inspect }
      expect(logged.join).not_to match(%r{44\.9|93\.1|987654|points/|nws\.example})
    end
  end
end
