# frozen_string_literal: true

require 'rails_helper'

# Which account changes send a security notice, to whom, how many — and which
# send nothing. Everything goes through the real controllers and the real
# mailer; assertions read ActionMailer::Base.deliveries.
RSpec.describe 'Account change notifications', type: :request do
  let(:password_subject) { 'Your Spot2Fish password was changed' }
  let(:email_subject) { 'Your Spot2Fish email address was changed' }
  let!(:user) { create(:user, email: 'angler@example.com', password: 'password') }

  before { deliveries.clear }

  def deliveries
    ActionMailer::Base.deliveries
  end

  # [recipients, subject] for every mail sent, in order: the whole outbox, so an
  # extra or misaddressed mail fails the example.
  def outbox
    deliveries.map { |mail| [mail.to + Array(mail.cc) + Array(mail.bcc), mail.subject] }
  end

  def update_account(attrs)
    put user_registration_path, params: { user: { current_password: 'password' }.merge(attrs) }
  end

  describe 'changing the password on the account page' do
    before { sign_in user }

    it 'sends exactly one password notice, to the account' do
      update_account(email: user.email, password: 'new-password', password_confirmation: 'new-password')

      expect(user.reload.valid_password?('new-password')).to be(true)
      expect(outbox).to eq([[['angler@example.com'], password_subject]])
    end

    it 'puts neither password nor any token in the mail' do
      update_account(email: user.email, password: 'new-password', password_confirmation: 'new-password')

      source = deliveries.last.to_s
      expect(source).not_to include('new-password')
      expect(source).not_to match(/token/i)
      expect(source).not_to include(user.reload.encrypted_password)
    end

    it 'sends nothing more on the requests that follow' do
      update_account(email: user.email, password: 'new-password', password_confirmation: 'new-password')
      get edit_user_registration_path
      patch my_profile_path, params: { user: { display_name: 'Captain' } }

      expect(deliveries.size).to eq(1)
    end

    it 'sends nothing when the current password is wrong' do
      put user_registration_path, params: {
        user: { email: user.email, password: 'new-password', password_confirmation: 'new-password',
                current_password: 'not-my-password' }
      }

      expect(user.reload.valid_password?('password')).to be(true)
      expect(deliveries).to be_empty
    end

    it 'sends nothing when the new password is rejected' do
      update_account(email: user.email, password: 'short', password_confirmation: 'short')
      update_account(email: user.email, password: 'new-password', password_confirmation: 'does-not-match')

      expect(user.reload.valid_password?('password')).to be(true)
      expect(deliveries).to be_empty
    end
  end

  describe 'resetting the password from an emailed link' do
    def request_reset
      post user_password_path, params: { user: { email: user.email } }
      deliveries.last.body.encoded[/reset_password_token=([^"&\s]+)/, 1]
    end

    it 'sends only the reset instructions when the link is requested' do
      request_reset

      expect(outbox).to eq([[['angler@example.com'], 'Reset password instructions']])
    end

    it 'sends exactly one password notice, to the account, when the reset completes' do
      token = request_reset
      deliveries.clear

      put user_password_path, params: {
        user: { reset_password_token: token, password: 'new-password', password_confirmation: 'new-password' }
      }

      expect(user.reload.valid_password?('new-password')).to be(true)
      expect(outbox).to eq([[['angler@example.com'], password_subject]])
      expect(deliveries.last.to_s).not_to include(token)
      expect(deliveries.last.to_s).not_to include('new-password')
    end

    it 'sends nothing when the token is wrong or the new password is rejected' do
      token = request_reset
      deliveries.clear

      put user_password_path, params: {
        user: { reset_password_token: 'not-the-token', password: 'new-password',
                password_confirmation: 'new-password' }
      }
      put user_password_path, params: {
        user: { reset_password_token: token, password: 'short', password_confirmation: 'short' }
      }

      expect(user.reload.valid_password?('password')).to be(true)
      expect(deliveries).to be_empty
    end

    it 'sends nothing when a reset is requested for an unknown address' do
      post user_password_path, params: { user: { email: 'nobody@example.com' } }

      expect(deliveries).to be_empty
    end
  end

  describe 'changing the email on the account page' do
    before { sign_in user }

    it 'sends exactly one email notice, to the old address and not the new one' do
      update_account(email: 'new@example.com')

      expect(user.reload.email).to eq('new@example.com')
      expect(outbox).to eq([[['angler@example.com'], email_subject]])
      expect(deliveries.last.body.encoded).to include('has been changed to new@example.com')
    end

    it 'puts no password or token in the mail' do
      update_account(email: 'new@example.com')

      source = deliveries.last.to_s
      expect(source).not_to match(/token/i)
      expect(source).not_to include('password')
    end

    it 'sends both notices once each when email and password change together' do
      update_account(email: 'new@example.com', password: 'new-password', password_confirmation: 'new-password')

      expect(outbox).to contain_exactly([['angler@example.com'], email_subject],
                                        [['new@example.com'], password_subject])
    end

    it 'sends nothing when the new address is taken, invalid or refused' do
      create(:user, email: 'taken@example.com')

      update_account(email: 'taken@example.com')
      update_account(email: 'not-an-address')
      put user_registration_path, params: { user: { email: 'new@example.com', current_password: 'wrong' } }

      expect(user.reload.email).to eq('angler@example.com')
      expect(deliveries).to be_empty
    end

    it 'sends nothing when the same address is re-submitted in another case' do
      update_account(email: 'Angler@Example.com')

      expect(deliveries).to be_empty
    end
  end

  describe 'things that must not send a notice' do
    it 'sends only the confirmation mail on sign-up' do
      expect do
        post user_registration_path, params: {
          user: { email: 'rookie@example.com', password: 'password', password_confirmation: 'password',
                  agreed_to_terms: '1', birthdate: 20.years.ago.to_date.to_s }
        }
      end.to change(User, :count).by(1)

      expect(outbox).to eq([[['rookie@example.com'], 'Confirmation instructions']])
    end

    it 'sends nothing on sign-in, sign-out, a profile edit, or an account edit that changes nothing' do
      post user_session_path, params: { user: { email: user.email, password: 'password' } }
      patch my_profile_path, params: { user: { display_name: 'Captain' } }
      update_account(email: user.email)
      update_account(email: user.email, password: '', password_confirmation: '')
      delete destroy_user_session_path

      expect(deliveries).to be_empty
    end

    it 'sends nothing when the account is deleted' do
      sign_in user

      expect { delete user_registration_path }.to change(User, :count).by(-1)
      expect(deliveries).to be_empty
    end
  end

  describe 'when the mail server is down' do
    let(:failing_delivery) do
      Class.new do
        def initialize(*); end

        def deliver!(_mail)
          raise Net::SMTPServerBusy, 'mail server unavailable'
        end
      end
    end

    around do |example|
      ActionMailer::Base.add_delivery_method(:failing, failing_delivery)
      original = [ActionMailer::Base.delivery_method, ActionMailer::Base.raise_delivery_errors]
      ActionMailer::Base.delivery_method = :failing
      ActionMailer::Base.raise_delivery_errors = true # as in production
      example.run
    ensure
      ActionMailer::Base.delivery_method, ActionMailer::Base.raise_delivery_errors = original
    end

    it 'still saves the change and answers normally' do
      sign_in user

      update_account(email: 'new@example.com', password: 'new-password', password_confirmation: 'new-password')

      expect(response).to have_http_status(:see_other)
      expect(user.reload).to have_attributes(email: 'new@example.com')
      expect(user.valid_password?('new-password')).to be(true)
    end
  end
end
