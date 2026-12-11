# frozen_string_literal: true

require 'rails_helper'

# Devise paranoid mode: the password-reset and confirmation-resend forms answer
# the same way whether or not the email belongs to an account, so they cannot
# be used to find out who has signed up.
RSpec.describe 'Account enumeration', type: :request do
  let!(:user) { create(:user, email: 'known@example.com') }

  describe 'requesting a password reset' do
    let(:message) { I18n.t('devise.passwords.send_paranoid_instructions') }

    it 'answers a registered email with the generic message and sends the email' do
      expect do
        post user_password_path, params: { user: { email: 'known@example.com' } }
      end.to change { ActionMailer::Base.deliveries.size }.by(1)

      expect(response).to redirect_to(new_user_session_path)
      expect(flash[:notice]).to eq(message)
    end

    it 'answers an unknown email identically, without sending anything' do
      expect do
        post user_password_path, params: { user: { email: 'nobody@example.com' } }
      end.not_to(change { ActionMailer::Base.deliveries.size })

      expect(response).to redirect_to(new_user_session_path)
      expect(flash[:notice]).to eq(message)
    end
  end

  describe 'resending confirmation instructions' do
    let(:message) { I18n.t('devise.confirmations.send_paranoid_instructions') }

    it 'answers an unconfirmed account with the generic message and sends the email' do
      user.update_columns(confirmed_at: nil)

      expect do
        post user_confirmation_path, params: { user: { email: 'known@example.com' } }
      end.to change { ActionMailer::Base.deliveries.size }.by(1)

      expect(response).to redirect_to(new_user_session_path)
      expect(flash[:notice]).to eq(message)
    end

    it 'answers an already-confirmed account identically, without sending anything' do
      expect do
        post user_confirmation_path, params: { user: { email: 'known@example.com' } }
      end.not_to(change { ActionMailer::Base.deliveries.size })

      expect(response).to redirect_to(new_user_session_path)
      expect(flash[:notice]).to eq(message)
    end

    it 'answers an unknown email identically' do
      post user_confirmation_path, params: { user: { email: 'nobody@example.com' } }

      expect(response).to redirect_to(new_user_session_path)
      expect(flash[:notice]).to eq(message)
    end
  end
end
