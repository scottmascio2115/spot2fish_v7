# frozen_string_literal: true

require 'rails_helper'

RSpec.describe AiMailer, type: :mailer do
  describe 'ai_email' do
    let(:user) { create(:user, email: 'angler@example.com') }
    let(:mail) { described_class.ai_email(user.id) }

    it 'renders the headers' do
      expect(mail.subject).to eq('Spot2fish - 🎣 Introducing Skipper Your AI Fishing Guide by Spot2fish 🌊')
      expect(mail.to).to eq([user.email])
      expect(mail.from).to eq(['scott@spot2fish.com'])
    end

    it 'introduces Skipper with a CTA to the fishing guide' do
      body = mail.body.encoded
      expect(body).to match(user.name)
      expect(body).to match('Skipper')
      expect(body).to include('https://www.spot2fish.com/ai/fishing_guide')
    end

    it 'is styled on-brand without third-party CSS frameworks' do
      body = mail.body.encoded
      expect(body).to include('#00838F') # Skipper accent
      expect(body).not_to include('bootstrap')
      expect(body).not_to include('font-awesome')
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
  end
end
