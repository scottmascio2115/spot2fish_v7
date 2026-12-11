# frozen_string_literal: true

require 'rails_helper'
require 'openssl'
require 'action_cable/subscription_adapter/redis'

# The hosted Redis is reached over TLS with a self-signed certificate. Here a
# TLS endpoint with such a certificate sits in front of the real Redis, and the
# production options (lib/redis_config.rb, config/cable.yml) are pointed at it
# with a rediss:// URL: the handshake only succeeds if `ssl_params` still
# reaches the client and still switches verification off.
RSpec.describe 'Redis over TLS with a self-signed certificate', :real_redis do
  let(:relay) { SelfSignedTlsRelay.new(RealRedis.host, RealRedis.port) }
  let(:tls_url) { "rediss://127.0.0.1:#{relay.port}/15" }

  after { relay.stop }

  it 'the production cache store connects, writes and reads through TLS' do
    allow(CacheErrorReporter).to receive(:call)
    store = RealRedis.cache_store(tls_url)

    expect(store.write('tls:key', 'through tls', expires_in: 60)).to be(true)
    expect(store.read('tls:key')).to eq('through tls')
    expect(store.increment('tls:counter', 1, expires_in: 60)).to eq(1)
    expect(RealRedis.client.ttl('tls:key')).to be_between(55, 60)
    expect(CacheErrorReporter).not_to have_received(:call)
  end

  it 'the config/cable.yml connection publishes and subscribes through TLS' do
    adapter = production_cable_server(tls_url).pubsub
    received = Queue.new

    adapter.subscribe('tls_channel', ->(message) { received << message }, -> { received << :subscribed })
    expect(received.pop(timeout: 5)).to eq(:subscribed)
    adapter.broadcast('tls_channel', 'over tls')

    expect(received.pop(timeout: 5)).to eq('over tls')
  ensure
    adapter&.shutdown
  end

  it 'a client that verifies the certificate is refused (so the options above are what makes it work)' do
    verifying = Redis.new(url: tls_url, timeout: 2)

    expect { verifying.ping }.to raise_error(Redis::CannotConnectError, /certificate verify failed/)
  end

  it 'the cache store without ssl_params degrades to a miss and reports it, instead of raising' do
    reported = []
    store = ActiveSupport::Cache.lookup_store(
      :redis_cache_store, url: tls_url, error_handler: ->(exception:, **) { reported << exception }
    )

    expect(store.read('tls:key')).to be_nil
    expect(reported.first).to be_a(Redis::CannotConnectError)
  end
end
