# frozen_string_literal: true

require 'rails_helper'

RSpec.describe CacheErrorReporter do
  let(:error) { Redis::CannotConnectError.new('Error connecting to Redis') }
  let(:clock) { [1_000.0] }

  before do
    described_class.reset!
    allow(described_class).to receive(:monotonic_now) { clock.first }
    allow(Sentry).to receive(:capture_exception)
    allow(Rails.logger).to receive(:warn)
  end

  after { described_class.reset! }

  def fail_once(method: :read)
    described_class.call(method: method, returning: nil, exception: error)
  end

  it 'reports the exception to Sentry as a warning, tagged with the cache method only' do
    fail_once(method: :increment)

    expect(Sentry).to have_received(:capture_exception).with(
      error,
      level: :warning,
      tags: { cache_method: 'increment' },
      extra: { failures_not_reported_since_last_report: 0 }
    )
  end

  it 'does not forward what the store was returning' do
    described_class.call(method: :read_multi, returning: { 'secret-key' => 'secret-value' }, exception: error)

    expect(Sentry).to have_received(:capture_exception) do |_exception, **options|
      expect(options.to_s).not_to include('secret')
    end
    expect(Rails.logger).not_to have_received(:warn).with(/secret/)
  end

  it 'logs a warning for every failure' do
    3.times { fail_once }

    expect(Rails.logger).to have_received(:warn).with(/Redis cache read failed: Redis::CannotConnectError/).exactly(3).times
  end

  it 'sends at most one report per interval' do
    5.times { fail_once }
    clock[0] += described_class::REPORT_INTERVAL - 1
    fail_once

    expect(Sentry).to have_received(:capture_exception).once
  end

  it 'reports again once the interval has passed, with the number of failures it skipped' do
    4.times { fail_once }
    clock[0] += described_class::REPORT_INTERVAL
    fail_once

    expect(Sentry).to have_received(:capture_exception).twice
    expect(Sentry).to have_received(:capture_exception).with(
      error, hash_including(extra: { failures_not_reported_since_last_report: 3 })
    )
  end

  it 'never raises, even when Sentry itself fails' do
    allow(Sentry).to receive(:capture_exception).and_raise(StandardError, 'sentry down')

    expect { fail_once }.not_to raise_error
  end

  # The real store, pointed at a port nothing listens on, the way production
  # wires it up (config/environments/production.rb).
  context 'with a Redis cache store that cannot connect' do
    let(:store) do
      ActiveSupport::Cache::RedisCacheStore.new(
        url: 'redis://127.0.0.1:1/0',
        connect_timeout: 0.2,
        reconnect_attempts: 0,
        error_handler: lambda do |method:, returning:, exception:|
          described_class.call(method: method, returning: returning, exception: exception)
        end
      )
    end

    it 'keeps the store failing soft and reports the outage once' do
      expect(store.read('some-key')).to be_nil
      expect(store.write('some-key', 'value')).to be_falsey
      expect(store.increment('counter')).to be_nil

      expect(Sentry).to have_received(:capture_exception).once.with(
        kind_of(Redis::BaseError), hash_including(level: :warning)
      )
    end

    # Documents what the outage costs: Rack::Attack counts through this store,
    # and a failed increment reads as "first request", so no throttle can trip.
    it 'leaves Rack::Attack counting every request as the first (throttles are off)' do
      cache = Rack::Attack::Cache.new(store: store)

      counts = Array.new(3) { cache.count('ai/ip:203.0.113.9', 1.hour) }

      expect(counts).to eq([1, 1, 1])
      expect(Sentry).to have_received(:capture_exception).once
    end
  end
end
