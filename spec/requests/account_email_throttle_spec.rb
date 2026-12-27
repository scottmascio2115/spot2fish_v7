# frozen_string_literal: true

require 'rails_helper'

# Password-reset and confirmation-resend send an email on demand. Without a
# cap they can be used to flood an inbox or to probe which addresses exist.
RSpec.describe 'Account email rate limiting', type: :request do
  include ActiveSupport::Testing::TimeHelpers

  # Rack::Attack tallies requests in Rails.cache, which is a :null_store in test
  # so nothing is ever counted. Swap in a real memory store for these examples
  # and restore it afterward so the throttle doesn't leak into other specs.
  around do |example|
    original = Rack::Attack.cache.store
    Rack::Attack.cache.store = ActiveSupport::Cache::MemoryStore.new
    example.run
    Rack::Attack.cache.store = original
  end

  # Rack::Attack windows are epoch-aligned; start at the top of a 20-minute
  # slot so a burst can never straddle two windows.
  before { travel_to Time.zone.at((Time.current.to_i / 1200) * 1200) }

  let!(:user) { create(:user, email: 'angler@example.com') }

  def email_params(email)
    { user: { email: email } }
  end

  shared_examples 'a throttled account-email endpoint' do
    it 'lets 10 requests from one IP through, then 429s the 11th' do
      10.times do
        post path, params: email_params("rate-#{SecureRandom.hex(4)}@example.com")
        expect(response).not_to have_http_status(:too_many_requests)
      end

      post path, params: email_params('rate-final@example.com')

      expect(response).to have_http_status(:too_many_requests)
      expect(request.env['rack.attack.matched']).to eq(ip_throttle)
      expect(response.body).to include('Skipper needs a breather')
    end

    it 'throttles repeated requests for one email even from changing IPs' do
      5.times do |i|
        post path, params: email_params('angler@example.com'), headers: { 'REMOTE_ADDR' => "10.0.0.#{i}" }
        expect(response).not_to have_http_status(:too_many_requests)
      end

      # Case and surrounding whitespace do not open a fresh counter.
      post path, params: email_params(' Angler@Example.com '), headers: { 'REMOTE_ADDR' => '10.0.0.99' }

      expect(response).to have_http_status(:too_many_requests)
      expect(request.env['rack.attack.matched']).to eq(email_throttle)
    end

    it 'counts format-suffixed requests against the same per-IP limit' do
      10.times do |i|
        post "#{path}#{%w[.html .json /][i % 3]}", params: email_params("rate-#{SecureRandom.hex(4)}@example.com")
        expect(response).not_to have_http_status(:too_many_requests)
      end

      post "#{path}.json", params: email_params('rate-final@example.com')

      expect(response).to have_http_status(:too_many_requests)
      expect(request.env['rack.attack.matched']).to eq(ip_throttle)
    end
  end

  describe 'requesting a password reset' do
    let(:path) { user_password_path }
    let(:ip_throttle) { 'password_resets/ip' }
    let(:email_throttle) { 'password_resets/email' }

    it_behaves_like 'a throttled account-email endpoint'

    it 'does not count submitting a new password (PUT) as a reset request' do
      11.times do
        put user_password_path, params: { user: { reset_password_token: 'nope', password: 'new-password' } }
        expect(response).not_to have_http_status(:too_many_requests)
      end
    end
  end

  describe 'resending confirmation instructions' do
    let(:path) { user_confirmation_path }
    let(:ip_throttle) { 'confirmations/ip' }
    let(:email_throttle) { 'confirmations/email' }

    it_behaves_like 'a throttled account-email endpoint'
  end

  it 'keeps separate counters for the two endpoints' do
    10.times { post user_password_path, params: email_params("rate-#{SecureRandom.hex(4)}@example.com") }

    post user_confirmation_path, params: email_params('someone@example.com')

    expect(response).not_to have_http_status(:too_many_requests)
  end
end
