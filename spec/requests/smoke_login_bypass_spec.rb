# frozen_string_literal: true

require 'rails_helper'

# Guards the security boundary of the smoke-test Turnstile bypass in
# Users::SessionsController#smoke_login_bypass?. Turnstile is stubbed to FAIL
# throughout (simulating live production keys), so the only way these logins can
# succeed is through the bypass — which must be tightly scoped.
RSpec.describe 'Smoke-test Turnstile bypass', type: :request do
  let(:smoke_email) { 'smoke@spot2fish.com' }
  let(:token) { 'smoke-secret-token-abc123' }
  let!(:smoke_user) { create(:user, email: smoke_email, password: 'password') }

  before do
    # Pretend we're in production with live keys: real verification fails.
    allow(TurnstileVerifier).to receive(:verify).and_return(false)
    # Make ENV the only source so the committed credentials (which now carry
    # real SMOKE_TEST_* values) don't bleed into the "inert by default" case.
    allow(Rails.application.credentials).to receive(:SMOKE_TEST_TOKEN).and_return(nil)
    allow(Rails.application.credentials).to receive(:SMOKE_TEST_EMAIL).and_return(nil)
  end

  def enable_smoke_env(token: self.token, email: smoke_email)
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with('SMOKE_TEST_TOKEN').and_return(token)
    allow(ENV).to receive(:[]).with('SMOKE_TEST_EMAIL').and_return(email)
  end

  def sign_in_smoke(headers: {}, email: smoke_email)
    post user_session_path,
         params: { user: { email: email, password: 'password' } },
         headers: headers
  end

  context 'when the bypass is configured' do
    before { enable_smoke_env }

    it 'signs in the smoke account when the secret header matches' do
      sign_in_smoke(headers: { 'X-Smoke-Test-Token' => token })

      expect(response).to redirect_to(feed_path)

      get feed_path
      expect(response).to have_http_status(:ok)
    end

    it 'matches the smoke email case-insensitively' do
      sign_in_smoke(headers: { 'X-Smoke-Test-Token' => token }, email: smoke_email.upcase)

      expect(response).to redirect_to(feed_path)
    end

    it 'rejects a correct token for a non-smoke email' do
      other = create(:user, email: 'angler@example.com', password: 'password')

      sign_in_smoke(headers: { 'X-Smoke-Test-Token' => token }, email: other.email)

      expect(response).to redirect_to(root_path(auth: 'login'))
      get feed_path
      expect(response).to redirect_to(new_user_session_path)
    end

    it 'rejects a wrong token for the smoke email' do
      sign_in_smoke(headers: { 'X-Smoke-Test-Token' => 'not-the-token' })

      expect(response).to redirect_to(root_path(auth: 'login'))
    end

    it 'rejects a missing token header' do
      sign_in_smoke

      expect(response).to redirect_to(root_path(auth: 'login'))
    end
  end

  context 'when the bypass is not configured (default)' do
    it 'is inert even with a header present' do
      # No SMOKE_TEST_* env vars set: the header must do nothing.
      sign_in_smoke(headers: { 'X-Smoke-Test-Token' => token })

      expect(response).to redirect_to(root_path(auth: 'login'))
      get feed_path
      expect(response).to redirect_to(new_user_session_path)
    end
  end
end
