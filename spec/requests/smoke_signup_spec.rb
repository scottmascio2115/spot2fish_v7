# frozen_string_literal: true

require 'rails_helper'

# The production smoke suite signs up a throwaway account every day
# (e2e/smoke.spec.ts). These specs pin the boundary around that: what the smoke
# token allows, for which addresses, and that nobody without it gains anything.
# Turnstile is stubbed to FAIL throughout (as with live production keys), so a
# sign-up or sign-in can only succeed through the token.
RSpec.describe 'Smoke sign-up accounts', type: :request do
  let(:token) { 'smoke-secret-token-abc123' }
  let(:smoke_email) { 'smoke@spot2fish.com' }
  let(:signup_email) { 'smoke-signup-0123456789abcdef@spot2fish-smoke.invalid' }
  let(:password) { 'sup3r-secret-pw' }
  let(:auth) { { 'X-Smoke-Test-Token' => token } }

  before do
    allow(TurnstileVerifier).to receive(:verify).and_return(false)
    allow(Rails.application.credentials).to receive_messages(SMOKE_TEST_TOKEN: nil, SMOKE_TEST_EMAIL: nil)
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with('SMOKE_TEST_TOKEN').and_return(token)
    allow(ENV).to receive(:[]).with('SMOKE_TEST_EMAIL').and_return(smoke_email)
    ActionMailer::Base.deliveries.clear
  end

  # The timing trap is off for the whole suite (spec/support/invisible_captcha.rb):
  # these examples post straight to the form like every other request spec.
  # Nothing here may switch it back on: a global left changed outlives the
  # example and refuses every sign-up in whichever specs happen to run next.

  def sign_up(email: signup_email, headers: auth, terms: '1')
    post user_registration_path, headers: headers, params: {
      user: { email: email, password: password, password_confirmation: password,
              birthdate: '1990-01-15', agreed_to_terms: terms }
    }
  end

  def smoke_signup(email: signup_email)
    create(:user, :smoke_test, email: email, password: password, password_confirmation: password, confirmed_at: nil)
  end

  describe 'signing up through the real form' do
    it 'creates a flagged, unconfirmed account and shows the check-your-email state' do
      expect { sign_up }.to change(User, :count).by(1)

      user = User.find_by!(email: signup_email)
      expect(user).to be_smoke_test
      expect(user).not_to be_confirmed
      expect(user).not_to be_admin
      expect(flash[:notice]).to match(/confirmation link has been sent/i)
    end

    it 'sends no mail and enqueues none, at sign-up or at confirmation' do
      expect { sign_up }.not_to have_enqueued_job
      User.find_by!(email: signup_email).confirm

      expect(ActionMailer::Base.deliveries).to be_empty
      expect(UserWelcomeJob).not_to have_been_enqueued
    end

    it 'keeps the account out of the social graph' do
      founder = create(:user, founder: true, official: true)
      guide = create(:user, official: true)

      sign_up
      expect(ConnectNewAnglerJob).not_to have_been_enqueued
      perform_enqueued_jobs

      user = User.find_by!(email: signup_email)
      expect(user.following).to be_empty
      expect(user.followers).to be_empty
      expect(founder.following).not_to include(user)
      expect(guide.followers).not_to include(user)
    end

    it 'still enforces the form rules: terms must be accepted' do
      expect { sign_up(terms: '0') }.not_to change(User, :count)

      expect(response.body).to match(/agreed to terms must be accepted/i)
    end

    it 'refuses the reserved address without the token, even with Turnstile solved' do
      allow(TurnstileVerifier).to receive(:verify).and_return(true)

      expect { sign_up(headers: {}) }.not_to change(User, :count)
      expect(response.body).to match(/email is reserved/i)
    end

    it 'refuses the reserved address with a wrong token' do
      allow(TurnstileVerifier).to receive(:verify).and_return(true)

      expect { sign_up(headers: { 'X-Smoke-Test-Token' => "#{token}x" }) }.not_to change(User, :count)
    end

    it 'gives the token no power over an ordinary address: Turnstile still decides' do
      expect { sign_up(email: 'angler@example.com') }.not_to change(User, :count)

      allow(TurnstileVerifier).to receive(:verify).and_return(true)
      expect { sign_up(email: 'angler@example.com') }.to change(User, :count).by(1)
      expect(User.find_by!(email: 'angler@example.com')).not_to be_smoke_test
    end

    it 'does not treat near-miss addresses as reserved' do
      allow(TurnstileVerifier).to receive(:verify).and_return(true)

      ['smoke-signup-0123456789abcdef@example.com',
       'smoke-signup-xyz@spot2fish-smoke.invalid',
       'smoke-signup-0123456789abcdef@spot2fish-smoke.invalid.example.com'].each do |email|
        sign_up(email: email)
        expect(User.find_by(email: email)&.smoke_test?).to be(false), email
      end
    end

    it 'is inert when no secret is configured' do
      allow(ENV).to receive(:[]).with('SMOKE_TEST_TOKEN').and_return(nil)

      expect { sign_up(headers: { 'X-Smoke-Test-Token' => '' }) }.not_to change(User, :count)
    end

    it 'cannot be created flagged by any other path' do
      user = build(:user, email: signup_email)

      expect(user).not_to be_valid
      expect(user.errors[:email]).to include('is reserved')
    end
  end

  describe 'POST /smoke_test/signups/confirm' do
    it 'confirms a sign-up smoke account' do
      user = smoke_signup

      post '/smoke_test/signups/confirm', params: { email: signup_email }, headers: auth

      expect(response).to have_http_status(:no_content)
      expect(user.reload).to be_confirmed
      expect(ActionMailer::Base.deliveries).to be_empty
    end

    it 'answers 404 and changes nothing without the token' do
      user = smoke_signup

      post '/smoke_test/signups/confirm', params: { email: signup_email }

      expect(response).to have_http_status(:not_found)
      expect(response.body).to be_empty
      expect(user.reload).not_to be_confirmed
    end

    it 'answers 404 for a wrong token, a prefix of the token, and an unconfigured secret' do
      user = smoke_signup

      ["#{token}x", token[0, 10], ''].each do |wrong|
        post '/smoke_test/signups/confirm', params: { email: signup_email }, headers: { 'X-Smoke-Test-Token' => wrong }
        expect(response).to have_http_status(:not_found)
      end

      allow(ENV).to receive(:[]).with('SMOKE_TEST_TOKEN').and_return(nil)
      post '/smoke_test/signups/confirm', params: { email: signup_email }, headers: auth
      expect(response).to have_http_status(:not_found)
      expect(user.reload).not_to be_confirmed
    end

    it 'never confirms a real account, even with the token' do
      angler = create(:user, email: 'angler@example.com', confirmed_at: nil)

      post '/smoke_test/signups/confirm', params: { email: angler.email }, headers: auth

      expect(response).to have_http_status(:not_found)
      expect(angler.reload).not_to be_confirmed
    end

    it 'never confirms the dedicated smoke account or an unflagged account' do
      dedicated = create(:user, :smoke_test, email: smoke_email, confirmed_at: nil)

      post '/smoke_test/signups/confirm', params: { email: smoke_email }, headers: auth

      expect(response).to have_http_status(:not_found)
      expect(dedicated.reload).not_to be_confirmed
    end

    it 'answers 404 for a reserved address that has no account' do
      post '/smoke_test/signups/confirm', params: { email: signup_email }, headers: auth

      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'DELETE /smoke_test/signups' do
    let(:other_email) { 'smoke-signup-fedcba9876543210@spot2fish-smoke.invalid' }

    def left_behind(email)
      smoke_signup(email: email).tap { |user| user.update_column(:created_at, 2.hours.ago) }
    end

    it 'without an address, removes the sign-up smoke accounts a crashed run left behind and nothing else' do
      left_behind(signup_email)
      left_behind(other_email)
      dedicated = create(:user, :smoke_test, email: smoke_email)
      angler = create(:user, email: 'angler@example.com')
      lookalike = create(:user, :smoke_test, email: 'smoke-signup-0123456789abcdef@example.com')

      delete '/smoke_test/signups', headers: auth

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq('removed' => 2)
      expect(User.where('email LIKE ?', '%@spot2fish-smoke.invalid')).to be_empty
      expect(User.where(id: [dedicated.id, angler.id, lookalike.id]).count).to eq(3)
    end

    it 'without an address, leaves the account of a run that is still in progress' do
      in_progress = smoke_signup

      delete '/smoke_test/signups', headers: auth

      expect(response.parsed_body).to eq('removed' => 0)
      expect(User.exists?(in_progress.id)).to be(true)
    end

    it 'with an address, removes that sign-up smoke account only, whatever its age' do
      mine = smoke_signup
      theirs = smoke_signup(email: other_email)

      delete '/smoke_test/signups', params: { email: signup_email }, headers: auth
      expect(response.parsed_body).to eq('removed' => 1)
      expect(User.exists?(mine.id)).to be(false)
      expect(User.exists?(theirs.id)).to be(true)

      delete '/smoke_test/signups', params: { email: signup_email }, headers: auth
      expect(response.parsed_body).to eq('removed' => 0)
    end

    it 'with an address outside the reserved pattern, removes nothing' do
      dedicated = create(:user, :smoke_test, email: smoke_email)
      angler = create(:user, email: 'angler@example.com')
      in_progress = smoke_signup

      [smoke_email, angler.email, ''].each do |email|
        delete '/smoke_test/signups', params: { email: email }, headers: auth
        expect(response.parsed_body).to eq('removed' => 0), email
      end
      expect(User.where(id: [dedicated.id, angler.id, in_progress.id]).count).to eq(3)
    end

    it 'answers 404 and deletes nothing without the token or with a wrong one' do
      user = smoke_signup

      delete '/smoke_test/signups'
      expect(response).to have_http_status(:not_found)

      delete '/smoke_test/signups', headers: { 'X-Smoke-Test-Token' => 'nope' }
      expect(response).to have_http_status(:not_found)

      expect(User.exists?(user.id)).to be(true)
    end
  end

  describe 'signing in as the sign-up account' do
    it 'skips Turnstile with the token once confirmed, and still needs the password' do
      smoke_signup.confirm

      post user_session_path, headers: auth, params: { user: { email: signup_email, password: 'wrong-password' } }
      get feed_path
      expect(response).to redirect_to(new_user_session_path)

      post user_session_path, headers: auth, params: { user: { email: signup_email, password: password } }
      expect(response).to redirect_to(feed_path)
    end

    it 'does not skip Turnstile without the token' do
      smoke_signup.confirm

      post user_session_path, params: { user: { email: signup_email, password: password } }

      expect(response).to redirect_to(root_path(auth: 'login'))
    end
  end

  describe 'where a sign-up smoke account never shows' do
    let!(:robot) do
      smoke_signup.tap do |user|
        user.confirm
        user.update!(display_name: 'Signup Robot', sign_in_count: 1, last_sign_in_at: Time.current)
      end
    end

    it 'is not in the Anglers directory or the people-to-follow suggestions' do
      sign_in create(:user)

      get profiles_path
      expect(response.body).not_to include('Signup Robot')

      get discover_path
      expect(response.body).not_to include('Signup Robot')
    end

    it 'is not counted in the admin growth and activity metrics' do
      create(:user)
      metrics = AdminMetrics.new

      expect(metrics.kpis).to include(total_users: 1, new_users_today: 1, new_users_week: 1)
      expect(metrics.activation_funnel.first).to eq(['Signed up', 1, 100.0])
      expect(metrics.sign_in_count_distribution.values.sum).to eq(1)
      expect(metrics.new_users_per_day.values.sum).to eq(1)
    end

    it 'is not a marketing or engagement mail recipient' do
      expect(User.marketing_recipients).not_to include(robot)
    end

    it 'is rate limited at the hooks per client address' do
      throttle = Rack::Attack.throttles.fetch('smoke_hooks/ip')

      expect(throttle.limit).to eq(20)
      expect(throttle.period).to eq(1.hour.to_i)
      request = Rack::Attack::Request.new(Rack::MockRequest.env_for('/smoke_test/signups', method: 'DELETE'))
      expect(throttle.block.call(request)).to eq(request.ip)
      other = Rack::Attack::Request.new(Rack::MockRequest.env_for('/feed'))
      expect(throttle.block.call(other)).to be_nil
    end
  end
end
