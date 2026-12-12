# frozen_string_literal: true

require 'rails_helper'

# Per-IP throttles count against the address the platform router vouches for.
# A client-supplied `Forwarded` header (RFC 7239), which the router passes
# through untouched and Rack 3 would otherwise prefer over X-Forwarded-For,
# must not let a client pick the address it is counted under.
RSpec.describe 'Per-IP throttles and client-supplied forwarding headers', type: :request do
  around do |example|
    original = Rack::Attack.cache.store
    Rack::Attack.cache.store = ActiveSupport::Cache::MemoryStore.new
    example.run
    Rack::Attack.cache.store = original
  end

  def attempt_login(headers)
    post user_session_path,
         params: { user: { email: "rate-#{SecureRandom.hex(4)}@example.com", password: 'wrong-password' } },
         headers: headers
  end

  it 'ignores a made-up Forwarded header when counting login attempts' do
    10.times do |i|
      attempt_login('Forwarded' => "for=203.0.113.#{i}")
      expect(response).not_to have_http_status(:too_many_requests)
    end

    attempt_login('Forwarded' => 'for=203.0.113.200')

    expect(response).to have_http_status(:too_many_requests)
  end

  it 'ignores a Forwarded header that names an IPv6 address or adds proto/host' do
    10.times do |i|
      attempt_login('Forwarded' => "for=\"[2001:db8::#{i}]\";proto=https;host=evil.example")
    end

    attempt_login('Forwarded' => 'for="[2001:db8::ffff]"')

    expect(response).to have_http_status(:too_many_requests)
  end

  # Behind the router the app sees REMOTE_ADDR = the router (a private address)
  # and X-Forwarded-For = "<whatever the client sent>, <the client>".
  it 'counts by the last X-Forwarded-For entry, which the router appends, not by entries a client prepends' do
    10.times do |i|
      attempt_login('REMOTE_ADDR' => '10.1.2.3', 'X-Forwarded-For' => "198.51.100.#{i}, 203.0.113.9")
    end

    attempt_login('REMOTE_ADDR' => '10.1.2.3', 'X-Forwarded-For' => '198.51.100.250, 203.0.113.9')

    expect(response).to have_http_status(:too_many_requests)
  end

  it 'still counts two real clients behind the router separately' do
    10.times { attempt_login('REMOTE_ADDR' => '10.1.2.3', 'X-Forwarded-For' => '203.0.113.9') }

    attempt_login('REMOTE_ADDR' => '10.1.2.3', 'X-Forwarded-For' => '203.0.113.10')

    expect(response).not_to have_http_status(:too_many_requests)
  end

  # Rails turns such a request away in its request logger, before the throttle
  # or any controller runs (IpSpoofAttackError, a 500 in production), so it can
  # neither sign in nor be used to dodge a counter.
  it 'never lets a request whose Client-Ip and X-Forwarded-For disagree reach the app' do
    headers = { 'REMOTE_ADDR' => '10.1.2.3', 'Client-Ip' => '198.51.100.1', 'X-Forwarded-For' => '203.0.113.9' }

    expect { attempt_login(headers) }.to raise_error(ActionDispatch::RemoteIp::IpSpoofAttackError)
  end

  it 'makes Rack ignore the Forwarded header for the request address, scheme and host' do
    env = Rack::MockRequest.env_for(
      'http://www.example.com/',
      'REMOTE_ADDR' => '10.1.2.3',
      'HTTP_X_FORWARDED_FOR' => '203.0.113.9',
      'HTTP_FORWARDED' => 'for=198.51.100.1;proto=https;host=evil.example'
    )
    request = Rack::Request.new(env)

    expect(request.ip).to eq('203.0.113.9')
    expect(request.scheme).to eq('http')
    expect(request.host).to eq('www.example.com')
  end

  # The address the throttles count, asked directly: the stack refuses a request
  # whose Client-Ip and X-Forwarded-For disagree before it gets this far, so the
  # fallback is exercised here on its own.
  describe 'Rack::Attack.client_ip' do
    def request_with(headers)
      Rack::Attack::Request.new(Rack::MockRequest.env_for('/', headers))
    end

    it 'falls back to the connecting peer when the forwarding headers contradict each other' do
      contradictory = Class.new do
        def to_s = raise(ActionDispatch::RemoteIp::IpSpoofAttackError, 'contradictory headers')
      end.new

      req = request_with('REMOTE_ADDR' => '203.0.113.9', 'action_dispatch.remote_ip' => contradictory)

      expect(Rack::Attack.client_ip(req)).to eq('203.0.113.9')
    end

    it 'uses the peer address when Rails has not resolved one, and nothing when there is none' do
      expect(Rack::Attack.client_ip(request_with('REMOTE_ADDR' => '203.0.113.9'))).to eq('203.0.113.9')
      expect(Rack::Attack.client_ip(request_with('REMOTE_ADDR' => ''))).to be_nil
    end
  end
end
