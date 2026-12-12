# frozen_string_literal: true

require 'redis'
require 'socket'

# Examples tagged `:real_redis` talk to a real Redis server instead of the test
# environment's :null_store and `test` cable adapter.
#
#   REDIS_TEST_URL   where it is (default redis://127.0.0.1:6379/15). The
#                    database is flushed before every tagged example, so point
#                    it at a database nothing else uses.
#   REDIS_REQUIRED=1 fail instead of skipping when no server answers. Set by
#                    .github/workflows/runtime-smoke.yml, whose Redis service
#                    container is the whole point of the job.
#
# With neither set and no local Redis, the tagged examples skip.
module RealRedis
  URL = ENV.fetch('REDIS_TEST_URL', 'redis://127.0.0.1:6379/15')

  module_function

  def required?
    ENV['REDIS_REQUIRED'] == '1'
  end

  def reachable?
    return @reachable unless @reachable.nil?

    @reachable = begin
      client.ping == 'PONG'
    rescue Redis::BaseError
      false
    end
  end

  # A plain connection for arranging and inspecting server state from specs.
  def client
    Redis.new(url: URL, timeout: 1)
  end

  def flush
    client.flushdb
  end

  def host
    URI(URL).host
  end

  def port
    URI(URL).port
  end

  # A URL nothing listens on: Redis as it looks during an outage.
  def closed_port_url
    server = TCPServer.new('127.0.0.1', 0)
    port = server.addr[1]
    server.close
    "redis://127.0.0.1:#{port}/1"
  end

  # The production cache store, built from the same options as
  # config/environments/production.rb, pointed at `url`.
  def cache_store(url = URL)
    ActiveSupport::Cache.lookup_store(:redis_cache_store, RedisConfig.cache_options(url))
  end

  def wait_until(seconds = 5)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + seconds
    loop do
      result = yield
      return result if result
      return nil if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline

      sleep 0.05 # sleep-ok: poll interval of a bounded wait for a condition
    end
  end
end

# The production section of config/cable.yml, evaluated as if REDIS_URL were
# `redis_url`.
module ProductionCableConfig
  def production_cable_config(redis_url)
    allow(ENV).to receive(:fetch).and_call_original
    allow(ENV).to receive(:fetch).with('REDIS_URL').and_return(redis_url)
    Rails.application.config_for(:cable, env: 'production').to_h.deep_symbolize_keys
  end

  # An Action Cable server running on that configuration.
  def production_cable_server(redis_url)
    configuration = ActionCable::Server::Configuration.new
    configuration.cable = production_cable_config(redis_url).with_indifferent_access
    configuration.logger = Logger.new(nil)
    ActionCable::Server::Base.new(config: configuration)
  end
end

RSpec.configure do |config|
  config.include ProductionCableConfig
  config.before(:each, :real_redis) do
    unless RealRedis.reachable?
      message = "No Redis server answered at #{RealRedis::URL}"
      raise "#{message}, and REDIS_REQUIRED=1 forbids skipping." if RealRedis.required?

      # test-off: the :real_redis examples need a Redis server, which the main RSpec legs do not start |
      # tracking: runtime-smoke.yml runs them against one with REDIS_REQUIRED=1 (skip becomes failure)
      skip "#{message} (set REDIS_TEST_URL to run these examples)."
    end
    RealRedis.flush
  end
end
