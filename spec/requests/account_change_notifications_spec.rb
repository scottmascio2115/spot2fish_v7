# frozen_string_literal: true

require 'rails_helper'

# Which account changes send a security notice, to whom — and which don't.
RSpec.describe 'Account change notifications', type: :request do
  let(:user) { create(:user, email: 'angler@example.com', password: 'password') }

  def deliveries
    ActionMailer::Base.deliveries
  end

  def update_account(attrs)
    put user_registration_path, params: { user: { current_password: 'password' }.merge(attrs) }
  end

  describe 'changing the password on the account page' do
    before { sign_in user }

    it 'emails a password-changed notice to the account' do
      expect do
        update_account(email: user.email, password: 'new-password', password_confirmation: 'new-password')
      end.to change(deliveries, :size).by(1)

      expect(user.reload.valid_password?('new-password')).to be(true)
      expect(deliveries.last).to have_attributes(to: ['angler@example.com'],
                                                 subject: 'Your Spot2Fish password was changed')
    end

    it 'sends nothing when the change is rejected' do
      expect do
        put user_registration_path, params: {
          user: { email: user.email, password: 'new-password', password_confirmation: 'new-password',
                  current_password: 'not-my-password' }
        }
      end.not_to change(deliveries, :size)
    end
  end

  describe 'completing a password reset' do
    it 'emails a password-changed notice to the account' do
      token = user.send_reset_password_instructions

      expect do
        put user_password_path, params: {
          user: { reset_password_token: token, password: 'new-password', password_confirmation: 'new-password' }
        }
      end.to change(deliveries, :size).by(1)

      expect(deliveries.last).to have_attributes(to: ['angler@example.com'],
                                                 subject: 'Your Spot2Fish password was changed')
    end
  end

  describe 'changing the email on the account page' do
    before { sign_in user }

    it 'emails an email-changed notice to the old address only' do
      expect { update_account(email: 'new@example.com') }.to change(deliveries, :size).by(1)

      expect(user.reload.email).to eq('new@example.com')
      expect(deliveries.last).to have_attributes(to: ['angler@example.com'],
                                                 subject: 'Your Spot2Fish email address was changed')
      expect(deliveries.last.body.encoded).to include('has been changed to new@example.com')
    end

    it 'sends both notices, to the old address and the account, when email and password change together' do
      expect do
        update_account(email: 'new@example.com', password: 'new-password', password_confirmation: 'new-password')
      end.to change(deliveries, :size).by(2)

      expect(deliveries.last(2).map(&:subject)).to contain_exactly('Your Spot2Fish email address was changed',
                                                                   'Your Spot2Fish password was changed')
    end
  end

  describe 'things that must not send a notice' do
    it 'does not notify on sign-up' do
      expect do
        post user_registration_path, params: {
          user: { email: 'rookie@example.com', password: 'password', password_confirmation: 'password',
                  agreed_to_terms: '1', birthdate: 20.years.ago.to_date.to_s }
        }
      end.to change(User, :count).by(1)

      expect(deliveries.map(&:subject)).not_to include('Your Spot2Fish password was changed',
                                                       'Your Spot2Fish email address was changed')
    end

    it 'does not notify on sign-in, a profile edit, or an account edit that changes nothing' do
      post user_session_path, params: { user: { email: user.email, password: 'password' } }

      expect do
        patch my_profile_path, params: { user: { display_name: 'Captain' } }
        update_account(email: user.email)
      end.not_to change(deliveries, :size)
    end

    it 'does not notify when a password reset is only requested' do
      user

      post user_password_path, params: { user: { email: user.email } }

      expect(deliveries.map(&:subject)).not_to include('Your Spot2Fish password was changed')
    end
  end
end
