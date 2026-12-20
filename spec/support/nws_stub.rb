# frozen_string_literal: true

require 'webmock'
require 'webmock/rspec/matchers'

# The National Weather Service API (api.weather.gov) faked at the HTTP level
# (WebMock), for specs that run the real NwsForecast client. Tag the example
# group `:nws_stub`, then:
#
#   stub_nws_points                    # /points/44.99,-93.12 -> points.json
#   stub_nws_forecast                  # the forecast URL points.json names -> forecast.json
#
# In the test environment the client talks to NwsStub::BASE_URL (a .test host,
# config/environments/test.rb), so an unstubbed call fails with a connection
# error instead of reaching NWS. The tag also swaps the :null_store cache for a
# MemoryStore, so the client's caching and back-off can be seen, and restores
# both afterwards.
module NwsStub
  include WebMock::API
  include WebMock::Matchers # a_request(...)/have_been_made, without webmock/rspec's global hooks

  BASE_URL = 'https://nws.example.test'
  POSITION = '44.99,-93.12'
  FORECAST_PATH = '/gridpoints/MPX/107,69/forecast'
  FORECAST_URL = "#{BASE_URL}#{FORECAST_PATH}".freeze

  def nws_fixture(name)
    Rails.root.join('spec/fixtures/files/nws', "#{name}.json").read
  end

  def nws_points_url(position = POSITION)
    "#{BASE_URL}/points/#{position}"
  end

  def nws_forecast_url(url = FORECAST_URL)
    "#{url}?units=us"
  end

  def stub_nws_points(position = POSITION, body: nws_fixture('points'), status: 200)
    stub_request(:get, nws_points_url(position))
      .to_return(status: status, body: body, headers: { 'Content-Type' => 'application/geo+json' })
  end

  def stub_nws_forecast(url = FORECAST_URL, body: nws_fixture('forecast'), status: 200)
    stub_request(:get, nws_forecast_url(url))
      .to_return(status: status, body: body, headers: { 'Content-Type' => 'application/geo+json' })
  end

  # A points answer naming another forecast URL.
  def nws_points_naming(forecast_url)
    { properties: { forecast: forecast_url } }.to_json
  end
end

RSpec.configure do |config|
  config.include NwsStub, :nws_stub

  config.around(:each, :nws_stub) do |example|
    # Rack::Attack builds its counter store from Rails.cache the first time a
    # request reaches it, and keeps it for the process. Build it now, from the
    # test's :null_store, or a request spec that runs first under this tag
    # leaves it counting in the swapped MemoryStore for the rest of the run.
    Rack::Attack.cache
    cache = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    WebMock.enable!
    WebMock.disable_net_connect!
    example.run
  ensure
    Rails.cache = cache
    WebMock.allow_net_connect!
    WebMock.reset!
    WebMock.disable!
  end
end
