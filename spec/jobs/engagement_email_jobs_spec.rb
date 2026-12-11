# frozen_string_literal: true

require 'rails_helper'

# CommentNotificationJob, FirstFollowerEmailJob and UserWelcomeJob had no spec,
# and the model callbacks that enqueue them return early in the test
# environment — so nothing ever ran job -> mailer -> template together. These
# perform each job for real and assert on what actually lands in the outbox, so
# an argument-shape mismatch between a job and its mailer fails here.
RSpec.describe 'Engagement email jobs', type: :job do
  let(:deliveries) { ActionMailer::Base.deliveries }

  before { deliveries.clear }

  describe CommentNotificationJob do
    let(:author)    { create(:user, email: 'author@example.com') }
    let(:commenter) { create(:user, display_name: 'Reel Deal') }
    let(:post)      { create(:post, user: author) }
    let(:comment)   { create(:comment, commentable: post, user: commenter, body: 'What a slab!') }

    it 'delivers exactly one email, to the post author only' do
      expect { described_class.new.perform(comment.id) }.to change(deliveries, :size).by(1)

      mail = deliveries.last
      expect(mail.to).to eq([author.email])
      expect(mail.cc).to be_blank
      expect(mail.bcc).to be_blank
      expect(mail.subject).to eq('💬 Reel Deal commented on your post')
    end

    it 'renders the comment and a link back to the post' do
      described_class.new.perform(comment.id)

      body = deliveries.last.body.decoded
      expect(body).to include('What a slab!')
      expect(body).to include("/posts/#{post.id}")
      expect(body).not_to include(commenter.email)
    end

    it 'raises rather than mailing anyone when the comment is gone' do
      expect { described_class.new.perform(0) }.to raise_error(ActiveRecord::RecordNotFound)
      expect(deliveries).to be_empty
    end
  end

  describe FirstFollowerEmailJob do
    let(:followed) { create(:user, email: 'me@example.com') }
    let(:follower) { create(:user, display_name: 'Marlin Mike') }
    let(:follow)   { create(:follow, follower: follower, followed: followed) }

    it 'delivers exactly one email, to the followed angler only' do
      expect { described_class.new.perform(follow.id) }.to change(deliveries, :size).by(1)

      mail = deliveries.last
      expect(mail.to).to eq([followed.email])
      expect(mail.cc).to be_blank
      expect(mail.bcc).to be_blank
      expect(mail.subject).to eq("🎉 You've got your first follower on Spot2Fish!")
    end

    it 'names the follower and links their profile without exposing their email' do
      described_class.new.perform(follow.id)

      body = deliveries.last.body.decoded
      expect(body).to include('Marlin Mike')
      expect(body).to include("/profiles/#{follower.id}")
      expect(body).not_to include(follower.email)
    end

    it 'raises rather than mailing anyone when the follow is gone' do
      expect { described_class.new.perform(0) }.to raise_error(ActiveRecord::RecordNotFound)
      expect(deliveries).to be_empty
    end
  end

  describe UserWelcomeJob do
    let(:user) { create(:user, email: 'new.angler@example.com') }

    it 'delivers exactly one welcome email, to that user only' do
      user
      deliveries.clear

      expect { described_class.new.perform(user.id) }.to change(deliveries, :size).by(1)

      mail = deliveries.last
      expect(mail.to).to eq([user.email])
      expect(mail.subject).to eq('Welcome to Spot2Fish!')
      expect(mail.body.decoded).to include('Welcome to Spot2Fish!')
    end

    it 'raises rather than mailing anyone when the user is gone' do
      expect { described_class.new.perform(0) }.to raise_error(ActiveRecord::RecordNotFound)
      expect(deliveries).to be_empty
    end
  end
end
