# frozen_string_literal: true

require 'rails_helper'

RSpec.describe RedisConfig do
  let(:tls_url) { 'rediss://:secret@redis.example.test:6380/2' }
  let(:plain_url) { 'redis://redis.example.test:6379/1' }

  describe '.url' do
    it 'reads REDIS_URL' do
      expect(described_class.url('REDIS_URL' => tls_url)).to eq(tls_url)
    end

    it 'falls back to the local default' do
      expect(described_class.url({})).to eq('redis://localhost:6379/1')
    end
  end

  describe '.ssl_params' do
    it 'skips peer verification for a rediss:// URL (the hosted Redis has a self-signed chain)' do
      expect(described_class.ssl_params(tls_url)).to eq(verify_mode: OpenSSL::SSL::VERIFY_NONE)
    end

    it 'is empty for a plain redis:// URL' do
      expect(described_class.ssl_params(plain_url)).to eq({})
    end
  end

  describe '.cache_options' do
    it 'carries the URL, the TLS parameters and the error handler for rediss://' do
      options = described_class.cache_options(tls_url)

      expect(options).to include(url: tls_url, ssl_params: { verify_mode: OpenSSL::SSL::VERIFY_NONE })
      expect(options[:error_handler]).to respond_to(:call)
    end

    it 'leaves ssl_params out for redis://' do
      expect(described_class.cache_options(plain_url)).not_to have_key(:ssl_params)
    end

    it 'routes store errors to CacheErrorReporter' do
      error = Redis::CannotConnectError.new('down')
      allow(CacheErrorReporter).to receive(:call)

      described_class.cache_options(plain_url)[:error_handler].call(method: :read, returning: nil, exception: error)

      expect(CacheErrorReporter).to have_received(:call).with(method: :read, returning: nil, exception: error)
    end
  end

  # What the redis gem (redis-client underneath) makes of those options. This
  # is where an option rename between client versions would show up: an unknown
  # key raises in Redis.new, and a dropped ssl_params would leave verification on.
  describe 'the client configuration the options produce' do
    def client_config(redis)
      redis._client.config
    end

    def cache_client_config(url)
      store = ActiveSupport::Cache.lookup_store(:redis_cache_store, described_class.cache_options(url))
      store.redis.then { |redis| client_config(redis) }
    end

    def cable_client_config(url)
      cable = production_cable_config(url)
      [cable, client_config(ActionCable::SubscriptionAdapter::Redis.redis_connector.call(cable.merge(id: 'x')))]
    end

    it 'cache store over rediss://: TLS on, verification off, credentials and database from the URL' do
      config = cache_client_config(tls_url)

      expect(config.ssl?).to be(true)
      expect(config.ssl_params).to eq(verify_mode: OpenSSL::SSL::VERIFY_NONE)
      expect(config.ssl_context.verify_mode).to eq(OpenSSL::SSL::VERIFY_NONE)
      expect([config.host, config.port, config.db, config.password]).to eq(['redis.example.test', 6380, 2, 'secret'])
    end

    it 'cache store keeps the one-second timeouts Rails sets' do
      config = cache_client_config(tls_url)

      expect([config.connect_timeout, config.read_timeout, config.write_timeout]).to eq([1, 1, 1])
    end

    it 'cache store over redis://: no TLS' do
      expect(cache_client_config(plain_url).ssl?).to be(false)
    end

    it 'config/cable.yml over rediss://: TLS on, verification off, five-second timeouts' do
      cable, config = cable_client_config(tls_url)

      expect(cable[:adapter]).to eq('redis')
      expect(config.ssl?).to be(true)
      expect(config.ssl_context.verify_mode).to eq(OpenSSL::SSL::VERIFY_NONE)
      expect([config.connect_timeout, config.read_timeout, config.write_timeout]).to eq([5, 5, 5])
      expect([config.host, config.port, config.db]).to eq(['redis.example.test', 6380, 2])
    end

    it 'config/cable.yml keeps retrying a lost connection for about half a minute' do
      cable, _config = cable_client_config(tls_url) # building the client proves redis accepts the list

      expect(cable[:reconnect_attempts]).to eq([0, 0.25, 0.5, 1, 2, 4, 8, 15])
      expect(cable[:reconnect_attempts].sum).to be_between(25, 40)
    end

    it 'config/cable.yml over redis://: the ssl_params it always carries are accepted and unused' do
      _cable, config = cable_client_config(plain_url)

      expect(config.ssl?).to be(false)
    end
  end
end
