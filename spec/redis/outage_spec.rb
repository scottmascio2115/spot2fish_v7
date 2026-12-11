# frozen_string_literal: true

require 'rails_helper'

# Redis down: the production cache store pointed at a port nothing listens on.
# The store must degrade to "empty cache" without raising, the failure must be
# reported (lib/cache_error_reporter.rb, rate-limited), and the site must keep
# serving with the throttles failing open. Needs no Redis server, so it runs
# everywhere.
RSpec.describe 'Redis outage (connection refused)' do
  let(:store) { RealRedis.cache_store(RealRedis.closed_port_url) }

  before do
    CacheErrorReporter.reset!
    allow(Sentry).to receive(:capture_exception)
  end

  after { CacheErrorReporter.reset! }

  describe 'the cache store' do
    it 'reads as a miss, refuses writes and returns nil counters, without raising' do
      expect(store.read('k')).to be_nil
      expect(store.write('k', 'v')).to be_falsey
      expect(store.increment('k', 1, expires_in: 60)).to be_nil
      expect(store.delete('k')).to be(false)
      expect(store.read_multi('a', 'b')).to eq({})
      expect(store.fetch('k') { 2 + 2 }).to eq(4)
    end

    it 'reports the connection error to Sentry once, as a warning tagged with the cache method' do
      store.read('k')
      store.write('k', 'v')
      store.increment('k')

      expect(Sentry).to have_received(:capture_exception).once.with(
        an_instance_of(Redis::CannotConnectError),
        level: :warning,
        tags: { cache_method: 'read_entry' },
        extra: { failures_not_reported_since_last_report: 0 }
      )
    end

    it 'reports again after the quiet interval, with the number of failures it swallowed' do
      clock = [1_000.0]
      allow(CacheErrorReporter).to receive(:monotonic_now) { clock.first }
      3.times { store.read('k') }
      clock[0] += CacheErrorReporter::REPORT_INTERVAL + 1

      store.read('k')

      expect(Sentry).to have_received(:capture_exception).twice
      expect(Sentry).to have_received(:capture_exception).with(
        an_instance_of(Redis::CannotConnectError),
        hash_including(extra: { failures_not_reported_since_last_report: 2 })
      )
    end

    it 'logs every failure' do
      allow(Rails.logger).to receive(:warn)

      2.times { store.read('k') }

      expect(Rails.logger).to have_received(:warn).with(/\[cache\] Redis cache read_entry failed: Redis::CannotConnectError/).twice
    end

    it 'still serves the request when the reporter itself fails' do
      allow(Sentry).to receive(:capture_exception).and_raise(StandardError, 'sentry is down too')

      expect(store.read('k')).to be_nil
    end
  end

  describe 'the app', type: :request do
    around do |example|
      original_cache = Rails.cache
      original_throttle_store = Rack::Attack.cache.store
      Rails.cache = store
      Rack::Attack.cache.store = store
      example.run
    ensure
      Rails.cache = original_cache
      Rack::Attack.cache.store = original_throttle_store
    end

    it 'renders the landing page (which reads its stats through the cache)' do
      get root_path

      expect(response).to have_http_status(:ok)
      expect(Sentry).to have_received(:capture_exception).once
    end

    it 'renders the sign-in page' do
      get new_user_session_path

      expect(response).to have_http_status(:ok)
    end

    it 'keeps accepting sign-in attempts: throttles fail open instead of erroring' do
      user = create(:user, password: 'password')

      12.times do
        post user_session_path, params: { user: { email: "x-#{SecureRandom.hex(3)}@example.com", password: 'nope' } }
        expect(response).not_to have_http_status(:too_many_requests)
        expect(response.status).to be < 500
      end

      post user_session_path, params: { user: { email: user.email, password: 'password' } }
      expect(response).to be_redirect
      expect(controller.current_user).to eq(user)
    end
  end
end
