# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ReportMailer, type: :mailer do
  describe 'content_under_review' do
    it 'addresses the post author and explains the review and suspension risk' do
      author = create(:user, email: 'author@example.com')
      target = create(:post, user: author)

      mail = described_class.content_under_review('Post', target.id)

      expect(mail.to).to eq([author.email])
      expect(mail.from).to eq(['scott@spot2fish.com'])
      expect(mail.subject).to eq('Your post on Spot2Fish is under review')
      body = mail.body.encoded
      expect(body).to match(/under review/i)
      expect(body).to match(/hidden it from public view/i)
      expect(body).to match(/your account could be suspended/i)
    end

    it 'addresses a reported spot to its owner' do
      owner = create(:user, email: 'owner@example.com')
      target = create(:spot, users: [owner])

      mail = described_class.content_under_review('Spot', target.id)

      expect(mail.to).to eq([owner.email])
      expect(mail.subject).to eq('Your spot on Spot2Fish is under review')
    end

    it 'addresses reported catches and comments to their authors' do
      catch_author = create(:user)
      catch_target = create(:catch, user: catch_author)
      expect(described_class.content_under_review('Catch', catch_target.id).to).to eq([catch_author.email])

      comment_author = create(:user)
      comment = create(:comment, user: comment_author)
      expect(described_class.content_under_review('Comment', comment.id).to).to eq([comment_author.email])
    end

    it 'names a bite report' do
      author = create(:user, email: 'reporter@example.com')
      target = create(:spot_report, user: author, bite: :good)

      mail = described_class.content_under_review('SpotReport', target.id)

      expect(mail.to).to eq([author.email])
      expect(mail.subject).to eq('Your bite report on Spot2Fish is under review')
      expect(mail.body.encoded).to include('bite report')
    end

    it 'includes the shared unsubscribe footer to the /email_enroll form when signed_unsubscribe is off' do
      allow(FeatureFlag).to receive(:enabled?).and_call_original
      allow(FeatureFlag).to receive(:enabled?).with(:signed_unsubscribe, anything).and_return(false)
      target = create(:post)
      mail = described_class.content_under_review('Post', target.id)
      expect(mail.body.encoded).to include('https://www.spot2fish.com/email_enroll')
    end

    it 'includes the shared unsubscribe footer to the signed /unsubscribe page when signed_unsubscribe is on' do
      target = create(:post)
      mail = described_class.content_under_review('Post', target.id)
      expect(mail.body.encoded).to include('https://www.spot2fish.com/unsubscribe?token=')
      expect(mail['List-Unsubscribe-Post'].value).to eq('List-Unsubscribe=One-Click')
    end
  end
end
