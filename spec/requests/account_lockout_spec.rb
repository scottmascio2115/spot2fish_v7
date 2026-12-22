# frozen_string_literal: true

require 'rails_helper'

# Devise :lockable narrowed by SignInLock: 10 consecutive failed sign-ins pause
# *password sign-in* for 30 minutes. Sessions that are already signed in, on
# the web and in the iOS app, are left alone; the lock clears by time or by a
# completed password reset; and nothing a stranger can see says whether an
# address has an account or is locked.
RSpec.describe 'Account lockout', type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:native_ua) { 'Spot2Fish iOS/1.0 Hotwire Native iOS; Turbo Native iOS; iPhone' }
  let(:session_key) { Rails.application.config.session_options.fetch(:key) }
  let!(:user) { create(:user, email: 'angler@example.com', password: 'password') }

  def attempt(password, email: 'angler@example.com', headers: {}, remember: false)
    credentials = { email: email, password: password }
    credentials[:remember_me] = '1' if remember
    post user_session_path, params: { user: credentials }, headers: headers
  end

  def fail_sign_in(times)
    times.times { attempt('wrong-password') }
  end

  def signed_in?(headers: {})
    get feed_path, headers: headers
    response.status == 200
  end

  # Somebody else, with their own cookie jar, guessing at the account until it
  # locks. Leaves this example's own session untouched.
  def lock_by_guessing_from_elsewhere(times: 10)
    stranger = open_session
    times.times do
      stranger.post user_session_path, params: { user: { email: 'angler@example.com', password: 'a-guess' } }
    end
    expect(user.reload.access_locked?).to be(times >= 10)
  end

  it 'is configured as 10 attempts, 30 minutes, time-based unlock only' do
    expect(User.lock_strategy).to eq(:failed_attempts)
    expect(User.maximum_attempts).to eq(10)
    expect(User.unlock_strategy).to eq(:time)
    expect(User.unlock_in).to eq(30.minutes)
  end

  describe 'counting and locking' do
    it 'counts each failed attempt and locks on the 10th, not before' do
      (1..9).each do |n|
        attempt('wrong-password')
        expect(user.reload).to have_attributes(failed_attempts: n, locked_at: nil)
      end

      attempt('wrong-password')

      expect(user.reload).to be_access_locked
      expect(user.failed_attempts).to eq(10)
    end

    it 'still accepts the correct password after 9 failures' do
      fail_sign_in(9)

      attempt('password')

      expect(response).to redirect_to(feed_path)
      expect(signed_in?).to be(true)
    end

    it 'refuses even the correct password once locked' do
      fail_sign_in(10)

      attempt('password')

      expect(response).to redirect_to(root_path(auth: 'login'))
      expect(flash[:alert]).to eq('Invalid email or password.')
      expect(signed_in?).to be(false)
    end

    it 'does not lengthen the lock when attempts continue' do
      fail_sign_in(10)
      locked_at = user.reload.locked_at

      travel_to(10.minutes.from_now) { fail_sign_in(3) }

      expect(user.reload.locked_at).to eq(locked_at)
    end

    it 'sends no email when the account locks' do
      expect { fail_sign_in(11) }.not_to(change { ActionMailer::Base.deliveries.size })
    end

    it 'does not count failures against one account toward another' do
      other = create(:user, email: 'other@example.com', password: 'password')

      fail_sign_in(10)

      expect(other.reload.failed_attempts).to eq(0)
      attempt('password', email: 'other@example.com')
      expect(response).to redirect_to(feed_path)
    end

    it 'counts attempts on the same account whatever the case of the email' do
      5.times { attempt('wrong-password', email: 'ANGLER@Example.com') }
      fail_sign_in(5)

      expect(user.reload).to be_access_locked
    end
  end

  describe 'the failure counter' do
    it 'resets to zero on a successful sign-in' do
      fail_sign_in(4)
      expect(user.reload.failed_attempts).to eq(4)

      attempt('password')

      expect(response).to redirect_to(feed_path)
      expect(user.reload.failed_attempts).to eq(0)
    end

    it 'so 9 failures, a success, then 9 more never lock' do
      fail_sign_in(9)
      attempt('password')
      delete destroy_user_session_path
      fail_sign_in(9)

      expect(user.reload).not_to be_access_locked
      attempt('password')
      expect(response).to redirect_to(feed_path)
    end
  end

  describe 'unlocking by time' do
    before { fail_sign_in(10) }

    it 'stays locked inside the 30-minute window' do
      travel_to(29.minutes.from_now) do
        attempt('password')

        expect(signed_in?).to be(false)
      end
    end

    it 'unlocks by itself once 30 minutes have passed' do
      travel_to(31.minutes.from_now) do
        attempt('password')

        expect(response).to redirect_to(feed_path)
        expect(signed_in?).to be(true)
        expect(user.reload).to have_attributes(locked_at: nil, failed_attempts: 0)
      end
    end

    it 'starts a fresh count after the window (a wrong password does not re-lock at once)' do
      travel_to(31.minutes.from_now) do
        attempt('wrong-password')

        expect(user.reload).not_to be_access_locked
        expect(user.failed_attempts).to eq(1)
      end
    end
  end

  describe 'unlocking by password reset' do
    # The owner's way back in without waiting: the emailed link proves control
    # of the mailbox, which ten wrong guesses never can.
    it 'lifts the lock and signs the owner in when the emailed reset completes' do
      fail_sign_in(10)
      post user_password_path, params: { user: { email: user.email } }
      token = ActionMailer::Base.deliveries.last.body.encoded[/reset_password_token=([^"&\s]+)/, 1]

      put user_password_path, params: {
        user: { reset_password_token: token, password: 'brand-new-pw', password_confirmation: 'brand-new-pw' }
      }

      expect(user.reload).to have_attributes(locked_at: nil, failed_attempts: 0)
      expect(signed_in?).to be(true)

      delete destroy_user_session_path
      attempt('brand-new-pw')
      expect(response).to redirect_to(feed_path)
    end

    it 'keeps the lock when the reset is rejected' do
      fail_sign_in(10)
      token = user.send_reset_password_instructions

      put user_password_path, params: {
        user: { reset_password_token: token, password: 'short', password_confirmation: 'short' }
      }
      put user_password_path, params: {
        user: { reset_password_token: 'not-the-token', password: 'brand-new-pw',
                password_confirmation: 'brand-new-pw' }
      }

      expect(user.reload).to be_access_locked
      expect(signed_in?).to be(false)
    end
  end

  describe 'a session that was already signed in' do
    it 'stays signed in when someone else locks the account' do
      attempt('password')
      expect(signed_in?).to be(true)

      lock_by_guessing_from_elsewhere

      expect(signed_in?).to be(true)
      get edit_user_registration_path
      expect(response).to have_http_status(:ok)
    end

    it 'can still make changes while the account is locked' do
      attempt('password')
      lock_by_guessing_from_elsewhere

      patch my_profile_path, params: { user: { display_name: 'Still Here' } }

      expect(user.reload.display_name).to eq('Still Here')
    end

    it 'is not counted as a failed attempt, and does not unlock the account either' do
      attempt('password')
      lock_by_guessing_from_elsewhere

      3.times { expect(signed_in?).to be(true) }

      expect(user.reload).to be_access_locked
      expect(user.failed_attempts).to eq(10)
    end

    it 'comes back from the remember-me cookie alone (restarted browser)' do
      attempt('password', remember: true)
      lock_by_guessing_from_elsewhere

      cookies.delete(session_key)
      expect(cookies['remember_user_token']).to be_present

      expect(signed_in?).to be(true)
      expect(user.reload).to be_access_locked
      expect(cookies['remember_user_token']).to be_present
    end

    it 'can sign out, after which the lock applies to signing back in' do
      attempt('password')
      lock_by_guessing_from_elsewhere

      delete destroy_user_session_path
      expect(signed_in?).to be(false)

      attempt('password')
      expect(signed_in?).to be(false)
    end
  end

  describe 'the iOS app (same form and cookies, Turbo Native user agent)' do
    let(:native) { { 'User-Agent' => native_ua } }

    it 'stays signed in when the account is locked, including after a cold start' do
      attempt('password', headers: native, remember: true)
      expect(signed_in?(headers: native)).to be(true)

      lock_by_guessing_from_elsewhere

      expect(signed_in?(headers: native)).to be(true)
      expect(response.body).to match(/<body[^>]*class="[^"]*\bhotwire-native\b/)

      cookies.delete(session_key) # cold start: only the remember-me cookie survives
      expect(signed_in?(headers: native)).to be(true)
    end

    it 'keeps its push-token API working while the account is locked' do
      attempt('password', headers: native)
      lock_by_guessing_from_elsewhere

      expect do
        post api_v1_device_tokens_path, params: { token: 'a' * 64 }, headers: native
      end.to change(user.device_tokens, :count).by(1)
      expect(response).to have_http_status(:no_content)

      delete api_v1_device_token_path('a' * 64), headers: native
      expect(response).to have_http_status(:no_content)
    end

    it 'locks and unlocks password sign-in the same way as the web' do
      10.times { attempt('wrong-password', headers: native) }
      expect(user.reload).to be_access_locked

      attempt('password', headers: native)
      expect(signed_in?(headers: native)).to be(false)

      travel_to(31.minutes.from_now) do
        attempt('password', headers: native)
        expect(response).to redirect_to(feed_path)
      end
    end
  end

  describe 'other reasons an account is inactive still apply' do
    it 'refuses an unconfirmed account, locked or not' do
      user.update_column(:confirmed_at, nil)

      attempt('password')
      expect(signed_in?).to be(false)

      user.lock_access!
      attempt('password')
      expect(signed_in?).to be(false)
    end

    it 'ends a signed-in session whose account becomes unconfirmed' do
      attempt('password')
      expect(signed_in?).to be(true)

      user.update_column(:confirmed_at, nil)

      expect(signed_in?).to be(false)
    end
  end

  describe 'account enumeration (paranoid mode on)' do
    # Everything a stranger can observe about one sign-in attempt: status,
    # redirect target, flash, the cookies set, and the page they land on.
    def outcome
      seen = redirect_outcome + [response.cookies.keys.sort]
      follow_redirect!
      seen + [response.status, stable(response.body)]
    end

    def redirect_outcome
      [response.status, response.location, flash[:alert], flash[:notice]]
    end

    # The page minus what differs on every render for everyone: CSRF tokens,
    # CSP nonces and the signup honeypot's randomised wrapper.
    def stable(html)
      html.gsub(/name="authenticity_token" value="[^"]+"/, '')
          .gsub(/content="[^"]+"/, '').gsub(/nonce="[^"]+"/, '')
          .gsub(%r{<div class="subtitle_\d+">.*?</div>}m, '')
    end

    def unknown_email_outcome
      attempt('wrong-password', email: 'nobody@example.com')
      outcome
    end

    it 'is paranoid' do
      expect(Devise.paranoid).to be(true)
    end

    it 'answers every failure, 1st to 12th, exactly as it answers an unknown email' do
      unknown = unknown_email_outcome

      outcomes = Array.new(12) do
        attempt('wrong-password')
        outcome
      end

      expect(user.reload).to be_access_locked
      expect(outcomes.uniq).to eq([unknown])
      expect(unknown[2]).to eq('Invalid email or password.')
    end

    it 'answers the correct password on a locked account the same way' do
      unknown = unknown_email_outcome

      fail_sign_in(10)
      attempt('password')

      expect(outcome).to eq(unknown)
    end

    it 'answers the iOS app the same way too' do
      native = { 'User-Agent' => native_ua }
      attempt('wrong-password', email: 'nobody@example.com', headers: native)
      unknown = [response.status, response.location, flash[:alert]]

      10.times { attempt('wrong-password', headers: native) }
      attempt('password', headers: native)

      expect([response.status, response.location, flash[:alert]]).to eq(unknown)
    end

    it 'answers a password-reset request the same for locked, unlocked and unknown addresses' do
      create(:user, email: 'unlocked@example.com')
      fail_sign_in(10)
      follow_redirect! # show the sign-in failure flash so it is not carried over

      outcomes = %w[angler@example.com unlocked@example.com nobody@example.com].map do |email|
        post user_password_path, params: { user: { email: email } }
        [response.status, response.location, flash[:notice], flash[:alert]]
      end

      expect(outcomes.uniq.size).to eq(1)
    end

    it 'has no unlock endpoints to probe' do
      expect(Rails.application.routes.url_helpers).not_to respond_to(:new_user_unlock_path)

      get '/users/unlock/new'
      expect(response).to have_http_status(:not_found)
      post '/users/unlock', params: { user: { email: user.email } }
      expect(response).to have_http_status(:not_found)
      get '/users/unlock', params: { unlock_token: 'anything' }
      expect(response).to have_http_status(:not_found)
    end

    it 'never shows the "locked" or "last attempt" wording' do
      shown = Array.new(12) do
        attempt('wrong-password')
        follow_redirect!
        response.body
      end.join

      expect(shown).not_to include(I18n.t('devise.failure.locked'))
      expect(shown).not_to include(I18n.t('devise.failure.last_attempt'))
    end
  end

  describe 'together with the rack-attack sign-in throttles' do
    include_context 'at the start of a throttle window'

    # The throttle (5 attempts per email per 20 minutes) sits in front of Devise.
    around do |example|
      original = Rack::Attack.cache.store
      Rack::Attack.cache.store = ActiveSupport::Cache::MemoryStore.new
      example.run
    ensure
      Rack::Attack.cache.store = original
    end

    def attempt_from(ip, password)
      attempt(password, headers: { 'REMOTE_ADDR' => ip })
    end

    it 'throttled attempts never reach the counter, so one burst cannot lock an account' do
      statuses = Array.new(30) { |i| attempt_from("10.0.0.#{i}", 'wrong-password') }

      expect(statuses.first(5)).to all(eq(302))
      expect(statuses.drop(5)).to all(eq(429))
      expect(user.reload).to have_attributes(failed_attempts: 5, locked_at: nil)
    end

    it 'a forgetful owner hits the throttle first and gets in once it passes' do
      5.times { |i| attempt_from("10.0.0.#{i}", 'wrong-password') }
      expect(attempt_from('10.0.0.9', 'password')).to eq(429)

      travel_to(21.minutes.from_now) do
        attempt_from('10.0.0.9', 'password')

        expect(response).to redirect_to(feed_path)
        expect(user.reload.failed_attempts).to eq(0)
      end
    end

    it 'sustained guessing across throttle windows does lock, and the lock outlasts the throttle' do
      5.times { |i| attempt_from("10.0.0.#{i}", 'wrong-password') }
      travel_to(21.minutes.from_now) do
        5.times { |i| attempt_from("10.0.1.#{i}", 'wrong-password') }
      end
      expect(user.reload).to be_access_locked

      # Next throttle window, lock still running: the right password is refused.
      travel_to(42.minutes.from_now) do
        attempt_from('10.0.2.1', 'password')
        expect(response).to redirect_to(root_path(auth: 'login'))
      end

      # Lock expired (30 minutes after the 10th failure): back to normal.
      travel_to(63.minutes.from_now) do
        attempt_from('10.0.2.1', 'password')
        expect(response).to redirect_to(feed_path)
      end
    end

    it 'the signed-in owner is untouched by both layers while their email is hammered' do
      attempt('password')
      stranger = open_session
      30.times do |i|
        stranger.post user_session_path, params: { user: { email: user.email, password: 'a-guess' } },
                                         headers: { 'REMOTE_ADDR' => "10.0.3.#{i}" }
      end

      expect(signed_in?).to be(true)
    end
  end

  describe 'with paranoid mode off' do
    around do |example|
      original = Devise.paranoid
      Devise.paranoid = false
      example.run
    ensure
      Devise.paranoid = original
    end

    it 'warns on the last attempt and says when the account is locked, on the landing page' do
      fail_sign_in(9)
      expect(response).to redirect_to(root_path(auth: 'login'))
      expect(flash[:alert]).to eq(I18n.t('devise.failure.last_attempt'))

      fail_sign_in(1)
      expect(response).to redirect_to(root_path(auth: 'login'))
      expect(flash[:alert]).to eq(I18n.t('devise.failure.locked'))
    end
  end

  describe 'house accounts' do
    it 'keeps a locked official account visible to other anglers' do
      persona = create(:user, :official, display_name: 'Spot2Fish Guides')
      persona.lock_access!
      sign_in create(:user)

      get profile_path(persona)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Spot2Fish Guides')
    end
  end
end
