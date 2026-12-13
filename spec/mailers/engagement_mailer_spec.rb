# frozen_string_literal: true

require 'rails_helper'

RSpec.describe EngagementMailer, type: :mailer do
  describe 'first_follower' do
    let(:followed) { create(:user, email: 'me@example.com', display_name: 'Captain') }
    let(:follower) { create(:user, display_name: 'Marlin Mike') }
    let(:follow)   { create(:follow, follower: follower, followed: followed) }
    let(:mail)     { described_class.first_follower(follow.id) }

    it 'renders headers addressed to the followed member' do
      expect(mail.subject).to eq("🎉 You've got your first follower on Spot2Fish!")
      expect(mail.to).to eq([followed.email])
      expect(mail.from).to eq(['scott@spot2fish.com'])
    end

    it 'names the new follower and links to their profile' do
      body = mail.body.encoded
      expect(body).to match('Marlin Mike')
      expect(body).to include("https://www.spot2fish.com/profiles/#{follower.id}")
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

  describe 'new_comment' do
    let(:author)    { create(:user, email: 'author@example.com') }
    let(:commenter) { create(:user, display_name: 'Reel Deal') }
    let(:post)      { create(:post, user: author) }
    let(:comment)   { create(:comment, commentable: post, user: commenter, body: 'What a slab!') }
    let(:mail)      { described_class.new_comment(comment.id) }

    it 'renders headers addressed to the post author' do
      expect(mail.subject).to eq('💬 Reel Deal commented on your post')
      expect(mail.to).to eq([author.email])
      expect(mail.from).to eq(['scott@spot2fish.com'])
    end

    it 'includes the commenter, the comment body, and a link to the post' do
      body = mail.body.encoded
      expect(body).to match('Reel Deal')
      expect(body).to match('What a slab!')
      expect(body).to include("https://www.spot2fish.com/posts/#{post.id}")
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
