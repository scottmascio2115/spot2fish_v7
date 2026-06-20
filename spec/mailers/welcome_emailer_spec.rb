# spec/mailers/user_mailer_spec.rb

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe WelcomeEmailer, type: :mailer do
  describe 'send_welcome_email' do
    let(:user) { create(:user, email: 'test@example.com') }
    let(:mail) { WelcomeEmailer.send_welcome_email(user.id) }

    it 'renders the headers' do
      expect(mail.subject).to eq('Welcome to Spot2Fish!')
      expect(mail.to).to eq([user.email])
      expect(mail.from).to eq(['scott@spot2fish.com'])
    end

    it 'renders the body' do
      expect(mail.body.encoded).to match('Welcome to Spot2Fish!')
      expect(mail.body.encoded).to match("#{user.email} you have successfully signed up to Spot2Fish.")
      expect(mail.body.encoded).to match('Ask Skipper Your First Question')
      expect(mail.body.encoded).to match('Save Your First Spot from Google Maps')
    end

    it 'includes an unsubscribe link' do
      expect(mail.body.encoded).to include('https://www.spot2fish.com/email_enroll')
    end
  end
end
