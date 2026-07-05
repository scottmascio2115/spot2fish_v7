# frozen_string_literal: true

require 'rails_helper'

RSpec.describe IosAnnouncementMailer, type: :mailer do
  describe 'announce' do
    let(:mail) { described_class.announce(email: 'angler@example.com', name: 'Marla') }

    it 'renders headers' do
      expect(mail.subject).to eq('🎣 Spot2Fish is now on iPhone — get the app')
      expect(mail.to).to eq(['angler@example.com'])
      expect(mail.from).to eq(['scott@spot2fish.com'])
    end

    it 'greets a named recipient and highlights the app + features with CTAs' do
      body = mail.body.encoded
      expect(body).to match('Marla')
      expect(body).to match('Skipper')
      expect(body).to match('Fishing Crew feed')
      expect(body).to match('Catch Log')
      expect(body).to include('https://apps.apple.com/app/id1014977861')
      expect(body).to include('https://www.spot2fish.com/ai/fishing_guide')
      expect(body).to include('https://www.spot2fish.com/catches')
    end

    it 'falls back to a generic greeting for a nameless prospect' do
      body = described_class.announce(email: 'lead@example.com').body.encoded
      expect(body).to match('Hey angler')
    end

    it 'includes an unsubscribe link' do
      expect(mail.body.encoded).to include('https://www.spot2fish.com/email_enroll')
    end

    it 'embeds the logo and App Store QR code inline and references them' do
      %w[logo_black.png app_store_qr.png].each do |filename|
        attachment = mail.attachments.find { |a| a.filename == filename }
        expect(attachment).to be_present
        expect(attachment.inline?).to be true
        expect(attachment.content_type).to start_with('image/')
      end
      expect(mail.body.encoded).to include('cid:')
    end
  end
end
