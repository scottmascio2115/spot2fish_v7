# frozen_string_literal: true

require 'rails_helper'

# Rack::Attack's throttle counters ride on the production cache store. The
# other throttle specs use a MemoryStore; these run the same requests with the
# counters in a real Redis, through rack-attack's RedisCacheStore proxy.
RSpec.describe 'Rack::Attack throttles through a real Redis', :real_redis, type: :request do
  include_context 'at the start of a throttle window'

  let(:redis) { RealRedis.client }

  around do |example|
    original = Rack::Attack.cache.store
    Rack::Attack.cache.store = RealRedis.cache_store
    example.run
  ensure
    Rack::Attack.cache.store = original
  end

  def attempt_login(ip: '198.51.100.7', email: "rate-#{SecureRandom.hex(4)}@example.com")
    post user_session_path,
         params: { user: { email: email, password: 'wrong-password' } },
         headers: { 'REMOTE_ADDR' => ip }
  end

  def counter_keys(name)
    redis.keys("rack::attack:*:#{name}:*")
  end

  it 'uses the RedisCacheStore proxy' do
    expect(Rack::Attack.cache.store).to be_a(Rack::Attack::StoreProxy::RedisCacheStoreProxy)
  end

  it 'counts each attempt in Redis and blocks the 11th from one IP with a 429' do
    10.times do |i|
      attempt_login
      expect(response).not_to have_http_status(:too_many_requests)
      expect(redis.get(counter_keys('logins/ip').first).to_i).to eq(i + 1)
    end

    attempt_login

    expect(response).to have_http_status(:too_many_requests)
    expect(response.body).to include('Skipper needs a breather')
  end

  it 'gives the counter an expiry no longer than the throttle period' do
    attempt_login

    key = counter_keys('logins/ip').first
    expect(redis.ttl(key)).to be_between(1, 20.minutes.to_i + 1)
  end

  it 'keeps separate counts per IP' do
    11.times { attempt_login(ip: '198.51.100.7') }
    expect(response).to have_http_status(:too_many_requests)

    attempt_login(ip: '198.51.100.8')

    expect(response).not_to have_http_status(:too_many_requests)
  end

  it 'blocks the 6th attempt against one email across IPs' do
    5.times do |i|
      attempt_login(ip: "198.51.100.#{20 + i}", email: 'angler@example.com')
      expect(response).not_to have_http_status(:too_many_requests)
    end

    attempt_login(ip: '198.51.100.99', email: 'Angler@Example.com')

    expect(response).to have_http_status(:too_many_requests)
  end

  it 'shares the count between two store instances (two dynos)' do
    6.times { attempt_login }
    Rack::Attack.cache.store = RealRedis.cache_store
    4.times { attempt_login }
    expect(response).not_to have_http_status(:too_many_requests)

    attempt_login

    expect(response).to have_http_status(:too_many_requests)
  end

  it 'lets requests through again once the counter is gone' do
    11.times { attempt_login }
    expect(response).to have_http_status(:too_many_requests)

    redis.del(*counter_keys('logins/ip'))
    attempt_login

    expect(response).not_to have_http_status(:too_many_requests)
  end
end
