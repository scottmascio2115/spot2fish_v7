# frozen_string_literal: true

require 'rails_helper'

# The account emails an angler asks for from inside the iOS shell: sign-up's
# confirmation link, "Forgot your password?" and "Resend confirmation". The
# shell loads its tabs in parallel at launch while signed out, and their
# Set-Cookie responses race, so the CSRF token on a form it shows usually
# belongs to a session that lost. Sign-in and sign-up already skip CSRF for
# native requests (Users::SessionsController, Users::RegistrationsController);
# these specs pin the same for the two "email me" forms, with forgery
# protection on as it is in production.
RSpec.describe 'Native account recovery emails', type: :request do
  let(:native_ua) { 'Spot2Fish iOS/1.0 Hotwire Native iOS; Turbo Native iOS; iPhone' }
  let(:native) { { 'User-Agent' => native_ua } }

  around do |example|
    original = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true
    example.run
  ensure
    ActionController::Base.allow_forgery_protection = original
  end

  before { ActionMailer::Base.deliveries.clear }

  def mail_to(address)
    ActionMailer::Base.deliveries.select { |m| m.to.include?(address) }
  end

  describe 'POST /users/password (forgot password)' do
    let(:user) { create(:user) }

    it 'emails reset instructions to a native request without a usable CSRF token' do
      post user_password_path, params: { user: { email: user.email } }, headers: native

      expect(mail_to(user.email).map(&:subject)).to eq(['Reset password instructions'])
      expect(response).to redirect_to(new_user_session_path)
    end

    it 'still refuses a web request without a CSRF token' do
      post user_password_path, params: { user: { email: user.email } }

      expect(mail_to(user.email)).to be_empty
    end
  end

  describe 'POST /users/confirmation (resend confirmation)' do
    let(:user) { create(:user, confirmed_at: nil) }

    it 'resends the confirmation link to a native request without a usable CSRF token' do
      user
      ActionMailer::Base.deliveries.clear

      post user_confirmation_path, params: { user: { email: user.email } }, headers: native

      expect(mail_to(user.email).map(&:subject)).to eq(['Confirmation instructions'])
    end

    it 'still refuses a web request without a CSRF token' do
      user
      ActionMailer::Base.deliveries.clear

      post user_confirmation_path, params: { user: { email: user.email } }

      expect(mail_to(user.email)).to be_empty
    end
  end

  describe 'native sign-up' do
    let(:params) do
      {
        user: {
          email: 'new-angler@example.com', name: 'New Angler',
          password: 'password123', password_confirmation: 'password123',
          agreed_to_terms: '1', birthdate: 20.years.ago.to_date.to_s
        }
      }
    end

    it 'creates the account and emails the confirmation link without a usable CSRF token' do
      expect { post user_registration_path, params: params, headers: native }.to change(User, :count).by(1)

      expect(mail_to('new-angler@example.com').map(&:subject)).to eq(['Confirmation instructions'])
    end
  end

  describe 'PUT /users/password (completing a reset)' do
    def reset_password_for(user)
      token = user.send_reset_password_instructions
      put user_password_path, params: {
        user: { reset_password_token: token, password: 'new-password-1', password_confirmation: 'new-password-1' }
      }
    end

    # Forgery protection is off here: the reset form is a normal page with its
    # own token. These pin what a completed reset does to the account.
    around do |example|
      ActionController::Base.allow_forgery_protection = false
      example.run
    end

    it 'confirms an account whose confirmation email never arrived and signs the angler in' do
      user = create(:user, confirmed_at: nil)

      reset_password_for(user)

      expect(user.reload).to be_confirmed
      expect(response).to redirect_to(feed_path)
      get feed_path
      expect(response).to have_http_status(:ok)
    end

    it 'leaves the account unconfirmed when the reset fails' do
      user = create(:user, confirmed_at: nil)
      user.send_reset_password_instructions

      put user_password_path, params: {
        user: { reset_password_token: 'wrong', password: 'new-password-1', password_confirmation: 'new-password-1' }
      }

      expect(user.reload).not_to be_confirmed
    end

    it 'signs a confirmed angler in as before' do
      user = create(:user)

      reset_password_for(user)

      expect(response).to redirect_to(feed_path)
      expect(user.reload.valid_password?('new-password-1')).to be(true)
    end
  end
end
