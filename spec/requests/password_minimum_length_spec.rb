# frozen_string_literal: true

require 'rails_helper'

# The minimum password length is 8 for any password being *set* (sign-up,
# account edit, reset). It is never applied to a password that already exists:
# an account created under the old 6-character minimum keeps signing in.
RSpec.describe 'Password minimum length', type: :request do
  let(:too_short) { 'seven77' }
  let(:long_enough) { 'eight888' }

  # An account whose stored password predates the 8-character minimum.
  def legacy_user(password: 'sixsix')
    create(:user, email: 'legacy@example.com').tap do |user|
      user.update_column(:encrypted_password, Devise::Encryptor.digest(User, password))
    end
  end

  it 'is 8 characters' do
    expect(User.password_length.min).to eq(8)
  end

  describe 'signing up' do
    def sign_up(password)
      post user_registration_path, params: {
        user: { email: 'angler@example.com', password: password, password_confirmation: password,
                agreed_to_terms: '1', birthdate: 20.years.ago.to_date.to_s }
      }
    end

    it 'rejects a 7-character password and says why' do
      expect { sign_up(too_short) }.not_to change(User, :count)

      expect(response.body).to include('Password is too short (minimum is 8 characters)')
    end

    it 'accepts an 8-character password' do
      expect { sign_up(long_enough) }.to change(User, :count).by(1)
    end

    it 'states the minimum on the sign-up forms and enforces it client-side' do
      [root_path, new_user_registration_path].each do |path|
        get path

        expect(response.body).to include('supporting-text="8 characters minimum"'), "missing hint on #{path}"
        expect(response.body).to include('minlength="8"'), "missing minlength on #{path}"
      end
    end

    it 'states the minimum on the native (iOS) sign-up form' do
      get new_user_registration_path, headers: { 'User-Agent' => 'Spot2Fish iOS (Turbo Native)' }

      expect(response.body).to include('supporting-text="8 characters minimum"')
      expect(response.body).to include('minlength="8"')
    end
  end

  describe 'an account with a shorter existing password' do
    it 'still signs in' do
      user = legacy_user

      post user_session_path, params: { user: { email: user.email, password: 'sixsix' } }

      expect(response).to redirect_to(feed_path)
    end

    it 'can still update its account without changing the password' do
      user = legacy_user
      sign_in user

      put user_registration_path, params: {
        user: { email: 'renamed@example.com', password: '', password_confirmation: '', current_password: 'sixsix' }
      }

      expect(user.reload.email).to eq('renamed@example.com')
    end
  end

  describe 'changing a password from the account page' do
    let(:user) { create(:user) }

    before { sign_in user }

    def change_password(password)
      put user_registration_path, params: {
        user: { email: user.email, password: password, password_confirmation: password,
                current_password: 'password' }
      }
    end

    it 'rejects a 7-character password' do
      change_password(too_short)

      expect(response).to have_http_status(:unprocessable_content)
      expect(user.reload.valid_password?(too_short)).to be(false)
    end

    it 'accepts an 8-character password' do
      change_password(long_enough)

      expect(user.reload.valid_password?(long_enough)).to be(true)
    end

    it 'states the minimum on the form and enforces it client-side' do
      get edit_user_registration_path

      expect(response.body).to include('8 characters minimum')
      expect(response.body).to include('minlength="8"')
    end
  end

  describe 'resetting a password' do
    let(:user) { create(:user) }
    let(:token) { user.send_reset_password_instructions }

    def reset_password(password)
      put user_password_path, params: {
        user: { reset_password_token: token, password: password, password_confirmation: password }
      }
    end

    it 'rejects a 7-character password' do
      reset_password(too_short)

      expect(response).to have_http_status(:unprocessable_content)
      expect(user.reload.valid_password?(too_short)).to be(false)
    end

    it 'accepts an 8-character password' do
      reset_password(long_enough)

      expect(user.reload.valid_password?(long_enough)).to be(true)
    end

    it 'states the minimum on the form and enforces it client-side' do
      get edit_user_password_path(reset_password_token: token)

      expect(response.body).to include('supporting-text="8 characters minimum"')
      expect(response.body).to include('minlength="8"')
    end
  end
end
