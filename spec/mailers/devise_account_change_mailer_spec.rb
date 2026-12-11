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

  # reconfirmable is off, so an email change is immediate and only the old
  # address is told. Turning it on changes who gets what; revisit these specs.
  it 'runs without reconfirmable' do
    expect(Devise.reconfirmable).to be(false)
  end

  # The notices ride on the app-wide Action Mailer configuration (delivery
  # method, SMTP settings, link host, sender), which is what production.rb sets.
  # Nothing here may be overridden for Devise mail alone.
  describe 'delivery configuration' do
    it 'uses the same sender as every other app mailer' do
      expect(Devise.mailer_sender).to eq(ApplicationMailer.default[:from])
    end

    it 'inherits delivery method, SMTP settings and link host from Action Mailer' do
      %i[delivery_method smtp_settings default_url_options perform_deliveries raise_delivery_errors]
        .each do |setting|
        expect(described_class.public_send(setting)).to equal(ActionMailer::Base.public_send(setting)), setting.to_s
      end
    end

    it 'builds its one link on the configured mail host' do
      host = ActionMailer::Base.default_url_options.fetch(:host)

      links = described_class.password_change(user).body.encoded.scan(/href="([^"]+)"/).flatten
      expect(links).to eq(["http://#{host}/users/password/new"])
      expect(described_class.email_changed(user, to: 'old@example.com').body.encoded).not_to include('href=')
    end
  end
end
