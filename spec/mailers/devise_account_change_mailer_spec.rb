# frozen_string_literal: true

require 'rails_helper'

# The two Devise security notices: "your password was changed" and "your email
# address was changed".
RSpec.describe Devise::Mailer, type: :mailer do
  let(:user) { create(:user, email: 'angler@example.com') }

  describe 'password_change' do
    let(:mail) { described_class.password_change(user) }

    it 'is addressed to the account from the house sender' do
      expect(mail.to).to eq(['angler@example.com'])
      expect(mail.from).to eq(['scott@spot2fish.com'])
      expect(mail.subject).to eq('Your Spot2Fish password was changed')
    end

    it 'says what happened and links to the password reset form, without any secret' do
      body = mail.body.encoded

      expect(body).to include('password for your <strong>Spot2Fish</strong> account has just been changed')
      expect(body).to include('http://example.com/users/password/new')
      expect(body).not_to include('reset_password_token')
    end
  end

  describe 'email_changed' do
    before { user.update!(email: 'new@example.com') }

    let(:mail) { described_class.email_changed(user, to: 'angler@example.com') }

    it 'is addressed to the old address from the house sender' do
      expect(mail.to).to eq(['angler@example.com'])
      expect(mail.from).to eq(['scott@spot2fish.com'])
      expect(mail.subject).to eq('Your Spot2Fish email address was changed')
    end

    it 'names the new address and says how to object' do
      body = mail.body.encoded

      expect(body).to include('has been changed to new@example.com')
      expect(body).to include('Reply to this email right away')
    end
  end

  it 'has both notifications switched on' do
    expect(User.send_password_change_notification).to be(true)
    expect(User.send_email_changed_notification).to be(true)
  end
end
