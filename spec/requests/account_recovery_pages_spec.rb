# frozen_string_literal: true

require 'rails_helper'

# The signed-out account pages nothing else requested: confirming an email
# address, asking for a new confirmation or reset link, and backing out of
# sign-up. They are the only way back in for somebody locked out, and the
# route coverage check (spec/support/route_coverage.rb) found no spec that
# reached them.
RSpec.describe 'Account confirmation and recovery pages', type: :request do
  def unconfirmed_user
    create(:user).tap do |user|
      user.update_columns(confirmed_at: nil, confirmation_token: 'known-token', confirmation_sent_at: Time.current)
    end
  end

  describe 'GET /users/confirmation?confirmation_token=' do
    it 'confirms the account for the right token and sends the member to sign in' do
      user = unconfirmed_user

      get user_confirmation_path(confirmation_token: 'known-token')

      expect(user.reload).to be_confirmed
      expect(response).to redirect_to(new_user_session_path)
    end

    it 'confirms nobody for a wrong token' do
      user = unconfirmed_user

      get user_confirmation_path(confirmation_token: 'wrong-token')

      expect(user.reload).not_to be_confirmed
      expect(response.body).to include('Confirmation token is invalid')
    end

    it 'does not let an unconfirmed account sign in' do
      user = unconfirmed_user

      post user_session_path, params: { user: { email: user.email, password: user.password } }
      get feed_path

      expect(response).to redirect_to(new_user_session_path)
    end
  end

  describe 'GET /users/confirmation/new' do
    it 'shows the form to ask for a new confirmation link' do
      get new_user_confirmation_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Resend confirmation instructions')
    end
  end

  describe 'GET /users/password/new' do
    it 'shows the form to ask for a reset link' do
      get new_user_password_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(user_password_path, 'name="user[email]"')
    end

    it 'sends a signed-in member to the app instead' do
      sign_in create(:user)

      get new_user_password_path

      expect(response).to redirect_to(feed_path)
    end
  end

  describe 'GET /users/cancel' do
    it 'drops the half-finished sign-up and returns to the sign-up form' do
      get cancel_user_registration_path

      expect(response).to redirect_to(new_user_registration_path)
    end
  end
end
