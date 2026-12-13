# frozen_string_literal: true

require 'rails_helper'

RSpec.describe PhotoModerationMailer, type: :mailer do
  describe 'avatar_removed' do
    it 'tells the user their profile photo was removed' do
      user = create(:user, email: 'angler@example.com')

      mail = described_class.avatar_removed(user.id)

      expect(mail.to).to eq([user.email])
      expect(mail.from).to eq(['scott@spot2fish.com'])
      expect(mail.subject).to eq('Your profile photo on Spot2Fish was removed')

      body = mail.body.encoded
      expect(body).to match(/profile photo/i)
      expect(body).to match(/deemed inappropriate/i)
      expect(body).to match(/removed/i)
    end

    it 'greets the recipient by name' do
      user = create(:user)
      mail = described_class.avatar_removed(user.id)
      expect(mail.body.encoded).to include(user.name)
    end

    it 'includes the shared unsubscribe footer to the /email_enroll form when signed_unsubscribe is off' do
      allow(FeatureFlag).to receive(:enabled?).and_call_original
      allow(FeatureFlag).to receive(:enabled?).with(:signed_unsubscribe, anything).and_return(false)
      user = create(:user)
      mail = described_class.avatar_removed(user.id)
      expect(mail.body.encoded).to include('https://www.spot2fish.com/email_enroll')
    end

    it 'includes the shared unsubscribe footer to the signed /unsubscribe page when signed_unsubscribe is on' do
      user = create(:user)
      mail = described_class.avatar_removed(user.id)
      expect(mail.body.encoded).to include('https://www.spot2fish.com/unsubscribe?token=')
      expect(mail['List-Unsubscribe-Post'].value).to eq('List-Unsubscribe=One-Click')
    end
  end
end
