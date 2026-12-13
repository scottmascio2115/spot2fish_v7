# frozen_string_literal: true

require 'rails_helper'

RSpec.describe FeatureAnnouncementMailer, type: :mailer do
  describe 'announce' do
    let(:user) { create(:user, email: 'angler@example.com') }
    let(:mail) { described_class.announce(user.id) }

    it 'renders headers' do
      expect(mail.subject).to eq("🎣 What's new on Spot2Fish — meet your crew")
      expect(mail.to).to eq([user.email])
      expect(mail.from).to eq(['scott@spot2fish.com'])
    end

    it 'greets the member and highlights the new features with CTAs' do
      body = mail.body.encoded
      expect(body).to match(user.name)
      expect(body).to match('Skipper')
      expect(body).to match('Fishing Crew feed')
      expect(body).to match('Catch Log')
      expect(body).to include('https://www.spot2fish.com/ai/fishing_guide')
      expect(body).to include('https://www.spot2fish.com/catches')
      expect(body).to include('https://www.spot2fish.com/discover')
    end

    it 'includes an unsubscribe link to the /email_enroll form when signed_unsubscribe is off' do
      allow(FeatureFlag).to receive(:enabled?).and_call_original
      allow(FeatureFlag).to receive(:enabled?).with(:signed_unsubscribe, anything).and_return(false)
      expect(mail.body.encoded).to include('https://www.spot2fish.com/email_enroll')
    end

    it 'includes an unsubscribe link to the signed /unsubscribe page when signed_unsubscribe is on' do
      expect(mail.body.encoded).to include('https://www.spot2fish.com/unsubscribe?token=')
      expect(mail['List-Unsubscribe-Post'].value).to eq('List-Unsubscribe=One-Click')
    end

    it 'embeds the Spot2Fish logo inline and references it' do
      logo = mail.attachments.find { |a| a.filename == 'logo_black.png' }
      expect(logo).to be_present
      expect(logo.inline?).to be true
      expect(logo.content_type).to start_with('image/')
      expect(mail.body.encoded).to include('cid:')
    end
  end
end
