# frozen_string_literal: true

require 'rails_helper'

# Devise :lockable — 10 consecutive failed sign-ins lock an account for 30
# minutes; it unlocks by time alone (no unlock email, no unlock endpoint).
RSpec.describe 'Account lockout', type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:native_ua) { 'Spot2Fish iOS/1.0 Hotwire Native iOS; Turbo Native iOS; iPhone' }
  let!(:user) { create(:user, email: 'angler@example.com', password: 'password') }

  def attempt(password, email: 'angler@example.com', headers: {})
    post user_session_path, params: { user: { email: email, password: password } }, headers: headers
  end

  def fail_sign_in(times)
    times.times { attempt('wrong-password') }
  end

  def signed_in?
    get feed_path
    response.status == 200
  end

  it 'is configured as 10 attempts, 30 minutes, time-based unlock only' do
    expect(User.lock_strategy).to eq(:failed_attempts)
    expect(User.maximum_attempts).to eq(10)
    expect(User.unlock_strategy).to eq(:time)
    expect(User.unlock_in).to eq(30.minutes)
    expect(User.last_attempt_warning).to be(true)
  end

  describe 'locking' do
    it 'does not lock before the 10th failure' do
      fail_sign_in(9)

      expect(user.reload.failed_attempts).to eq(9)
      expect(user).not_to be_access_locked

      attempt('password')
      expect(response).to redirect_to(feed_path)
    end

    it 'locks on the 10th failure and then refuses even the correct password' do
      fail_sign_in(10)

      expect(user.reload).to be_access_locked

      attempt('password')

      expect(response).to redirect_to(root_path(auth: 'login'))
      expect(signed_in?).to be(false)
    end

    it 'sends no email when the account locks' do
      expect { fail_sign_in(10) }.not_to(change { ActionMailer::Base.deliveries.size })

      expect(user.reload.unlock_token).to be_nil
    end

    it 'does not count failures against one account toward another' do
      other = create(:user, email: 'other@example.com', password: 'password')

      fail_sign_in(10)

      expect(other.reload.failed_attempts).to eq(0)
      attempt('password', email: 'other@example.com')
      expect(response).to redirect_to(feed_path)
    end
  end

  describe 'unlocking' do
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

  describe 'the failure counter' do
    it 'resets to zero on a successful sign-in' do
      fail_sign_in(4)
      expect(user.reload.failed_attempts).to eq(4)

      attempt('password')

      expect(response).to redirect_to(feed_path)
      expect(user.reload.failed_attempts).to eq(0)
    end

    it 'treats a legacy NULL counter as zero' do
      user.update_column(:failed_attempts, nil)

      attempt('wrong-password')
      expect(user.reload.failed_attempts).to eq(1)

      attempt('password')
      expect(response).to redirect_to(feed_path)
    end
  end

  describe 'account enumeration (paranoid mode on)' do
    # What a stranger sees must be identical whether or not the address has an
    # account, at every stage: the last-attempt warning and the "locked"
    # message would both confirm that it does.
    def outcome
      [response.status, response.location, flash[:alert]]
    end

    it 'answers the 9th, 10th and later failures exactly as it answers an unknown email' do
      attempt('wrong-password', email: 'nobody@example.com')
      unknown = outcome

      outcomes = Array.new(11) do
        attempt('wrong-password')
        outcome
      end

      expect(outcomes).to all(eq(unknown))
      expect(unknown.last).to eq('Invalid email or password.')
    end

    it 'answers the correct password on a locked account the same way' do
      attempt('wrong-password', email: 'nobody@example.com')
      unknown = outcome

      fail_sign_in(10)
      attempt('password')

      expect(outcome).to eq(unknown)
    end

    it 'has no unlock endpoints to probe' do
      expect(Rails.application.routes.url_helpers).not_to respond_to(:new_user_unlock_path)

      get '/users/unlock/new'
      expect(response).to have_http_status(:not_found)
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

  describe 'the iOS app (same form, Turbo Native user agent)' do
    it 'signs in, locks and unlocks the same way' do
      attempt('password', headers: { 'User-Agent' => native_ua })
      expect(response).to redirect_to(feed_path)
      delete destroy_user_session_path, headers: { 'User-Agent' => native_ua }

      10.times { attempt('wrong-password', headers: { 'User-Agent' => native_ua }) }
      expect(user.reload).to be_access_locked

      travel_to(31.minutes.from_now) do
        attempt('password', headers: { 'User-Agent' => native_ua })
        expect(response).to redirect_to(feed_path)
      end
    end
  end

  # Devise checks "is this account active?" on every request, and a locked
  # account is not active — so a lock also ends sessions that were already
  # signed in. Pinned here because it is the larger half of the
  # denial-of-service trade-off: see the PR that introduced :lockable.
  describe 'a session that was already signed in' do
    it 'is signed out when the account gets locked, and is told why' do
      attempt('password')
      expect(signed_in?).to be(true)

      user.lock_access!

      get feed_path
      expect(response).to redirect_to(root_path(auth: 'login'))
      expect(flash[:alert]).to eq(I18n.t('devise.failure.locked'))
    end

    it 'loses its remember-me cookie too, so it must sign in again after the window' do
      post user_session_path, params: { user: { email: user.email, password: 'password', remember_me: '1' } }
      expect(signed_in?).to be(true)

      user.lock_access!
      get feed_path

      travel_to(31.minutes.from_now) do
        expect(signed_in?).to be(false)

        attempt('password')
        expect(response).to redirect_to(feed_path)
      end
    end
  end

  describe 'house accounts' do
    # Personas and the founder account are created with a random password
    # nobody holds; they never sign in, so a lock takes nothing from them.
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
