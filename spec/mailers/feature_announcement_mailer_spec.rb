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
  end
end
