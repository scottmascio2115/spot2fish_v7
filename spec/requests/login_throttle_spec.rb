# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Login rate limiting', type: :request do
  include_context 'at the start of a throttle window'

  # Rack::Attack tallies requests in Rails.cache, which is a :null_store in test
  # so nothing is ever counted. Swap in a real memory store for these examples
  # and restore it afterward so the throttle doesn't leak into other specs.
  around do |example|
    original = Rack::Attack.cache.store
    Rack::Attack.cache.store = ActiveSupport::Cache::MemoryStore.new
    example.run
    Rack::Attack.cache.store = original
  end

  let!(:user) { create(:user, email: 'angler@example.com', password: 'password') }

  def login_params(email:, password: 'wrong-password')
    { user: { email: email, password: password } }
  end

  it 'lets a burst of 10 attempts from one IP through, then 429s the 11th' do
    10.times do
      post user_session_path, params: login_params(email: "rate-#{SecureRandom.hex(4)}@example.com")
      expect(response).not_to have_http_status(:too_many_requests)
    end

    post user_session_path, params: login_params(email: 'rate-final@example.com')

    expect(response).to have_http_status(:too_many_requests)
    expect(request.env['rack.attack.matched']).to eq('logins/ip')
    expect(response.body).to include('Skipper needs a breather')
  end

  it 'throttles repeated attempts against one email even from changing IPs' do
    5.times do |i|
      post user_session_path,
           params: login_params(email: 'angler@example.com'),
           headers: { 'REMOTE_ADDR' => "10.0.0.#{i}" }
      expect(response).not_to have_http_status(:too_many_requests)
    end

    post user_session_path,
         params: login_params(email: 'ANGLER@example.com'), # case-insensitive key
         headers: { 'REMOTE_ADDR' => '10.0.0.99' }

    expect(response).to have_http_status(:too_many_requests)
    expect(request.env['rack.attack.matched']).to eq('logins/email')
  end

  # Rails routes a format suffix or trailing slash to the same action, so they
  # must share the plain path's counters rather than start fresh ones.
  %w[.html .json /].each do |suffix|
    it "counts #{suffix.inspect}-suffixed attempts against the per-IP limit" do
      10.times do
        post "#{user_session_path}#{suffix}", params: login_params(email: "rate-#{SecureRandom.hex(4)}@example.com")
        expect(response).not_to have_http_status(:too_many_requests)
      end

      post "#{user_session_path}#{suffix}", params: login_params(email: 'rate-final@example.com')

      expect(response).to have_http_status(:too_many_requests)
      expect(request.env['rack.attack.matched']).to eq('logins/ip')
    end
  end

  it 'counts suffixed and plain attempts against one email together' do
    ['', '.html', '.json', '/', ''].each_with_index do |suffix, i|
      post "#{user_session_path}#{suffix}",
           params: login_params(email: 'angler@example.com'),
           headers: { 'REMOTE_ADDR' => "10.0.0.#{i}" }
      expect(response).not_to have_http_status(:too_many_requests)
    end

    post "#{user_session_path}.json",
         params: login_params(email: ' Angler@Example.com '),
         headers: { 'REMOTE_ADDR' => '10.0.0.99' }

    expect(response).to have_http_status(:too_many_requests)
    expect(request.env['rack.attack.matched']).to eq('logins/email')
  end
end
