# frozen_string_literal: true

require 'rails_helper'

# The production cache store (same options as config/environments/production.rb)
# against a real Redis server. Covers every cache call the app makes
# (read/write with expiry in LocationGeocoder, fetch in LandingStats, fragment
# caching's read_multi/write, increment for Rack::Attack) plus recovery from a
# dropped connection.
RSpec.describe 'Redis cache store against a real Redis', :real_redis do
  let(:store) { RealRedis.cache_store }
  let(:redis) { RealRedis.client }

  it 'is a RedisCacheStore on the locked redis gem' do
    expect(store).to be_a(ActiveSupport::Cache::RedisCacheStore)
    expect(Gem.loaded_specs['redis'].version).to eq(Gem::Version.new(Redis::VERSION))
  end

  it 'writes and reads back strings, hashes and nil-like markers' do
    store.write('smoke:string', 'bass')
    store.write('smoke:hash', { 'lat' => 44.9, 'long' => -93.2 })
    store.write('smoke:marker', :not_found)

    expect(store.read('smoke:string')).to eq('bass')
    expect(store.read('smoke:hash')).to eq('lat' => 44.9, 'long' => -93.2)
    expect(store.read('smoke:marker')).to eq(:not_found)
    expect(store.read('smoke:missing')).to be_nil
  end

  it 'stores the entry in Redis with the requested expiry' do
    store.write('smoke:ttl', 'walleye', expires_in: 90.seconds)

    expect(redis.ttl('smoke:ttl')).to be_between(85, 90)
  end

  it 'expires entries' do
    store.write('smoke:short', 'pike', expires_in: 1.second)
    expect(store.read('smoke:short')).to eq('pike')

    expect(RealRedis.wait_until(4) { store.read('smoke:short').nil? }).to be(true)
    expect(redis.exists?('smoke:short')).to be(false)
  end

  it 'fetch computes once, then serves the cached value' do
    calls = 0
    2.times { store.fetch('smoke:fetch', expires_in: 1.minute) { calls += 1 } }

    expect(calls).to eq(1)
    expect(store.read('smoke:fetch')).to eq(1)
  end

  it 'deletes single entries and reports whether one existed' do
    store.write('smoke:delete', 1)

    expect(store.delete('smoke:delete')).to be(true)
    expect(store.exist?('smoke:delete')).to be(false)
    expect(store.delete('smoke:delete')).to be(false)
  end

  it 'delete_matched removes only the matching keys' do
    store.write('views/spots/1', 'a')
    store.write('views/spots/2', 'b')
    store.write('views/posts/1', 'c')

    store.delete_matched('views/spots/*')

    expect(store.read_multi('views/spots/1', 'views/spots/2', 'views/posts/1')).to eq('views/posts/1' => 'c')
  end

  it 'read_multi and write_multi round trip (fragment cache collections)' do
    store.write_multi({ 'smoke:a' => 1, 'smoke:b' => 2 }, expires_in: 1.minute)

    expect(store.read_multi('smoke:a', 'smoke:b', 'smoke:c')).to eq('smoke:a' => 1, 'smoke:b' => 2)
    expect(redis.ttl('smoke:a')).to be_between(55, 60)
  end

  it 'increments counters atomically and sets the expiry on first increment' do
    expect(store.increment('smoke:counter', 1, expires_in: 60)).to eq(1)
    expect(store.increment('smoke:counter', 1, expires_in: 60)).to eq(2)
    expect(store.increment('smoke:counter', 5)).to eq(7)
    expect(redis.ttl('smoke:counter')).to be_between(55, 60)
  end

  it 'counts correctly from concurrent threads through the connection pool' do
    threads = Array.new(8) { Thread.new { 25.times { store.increment('smoke:concurrent', 1, expires_in: 60) } } }
    threads.each(&:join)

    expect(redis.get('smoke:concurrent').to_i).to eq(200)
  end

  it 'reconnects by itself after the server drops the connection' do
    allow(CacheErrorReporter).to receive(:call)
    store.write('smoke:reconnect', 'before')
    killed = redis.call('CLIENT', 'KILL', 'TYPE', 'normal')

    expect(killed).to be >= 1
    expect(store.read('smoke:reconnect')).to eq('before')
    expect(store.write('smoke:reconnect', 'after')).to be(true)
    expect(store.read('smoke:reconnect')).to eq('after')
    expect(CacheErrorReporter).not_to have_received(:call)
  end
end
