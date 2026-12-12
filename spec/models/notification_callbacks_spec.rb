# frozen_string_literal: true

require 'rails_helper'

# Comment#notify_post_author, Follow#notify_first_follower and
# User#send_welcome_email all bail out while engagement mail is switched off
# (config.x.engagement_mail, off under RSpec), so the rest of the suite never
# runs the branch production runs. Here the switch is on and the queue is
# swapped for a same-thread run of the job (retry and discard handlers
# included), leaving the real chain:
# callback -> job -> mailer -> template -> outbox.
RSpec.describe 'Notification callbacks outside the test environment' do
  let(:deliveries) { ActionMailer::Base.deliveries }

  def perform_inline(*job_classes)
    job_classes.each do |job|
      allow(job).to receive(:perform_later) { |*args| job.perform_now(*args) }
    end
  end

  def subjects
    deliveries.map(&:subject)
  end

  before do
    allow(ApplicationRecord).to receive(:engagement_mail_enabled?).and_return(true)
    perform_inline(CommentNotificationJob, FirstFollowerEmailJob, UserWelcomeJob)
    deliveries.clear
  end

  describe 'commenting on a post' do
    let(:author)    { create(:user, email: 'author@example.com') }
    let(:commenter) { create(:user, display_name: 'Reel Deal') }
    let(:post)      { create(:post, user: author) }

    it 'emails the post author about the new comment' do
      post
      deliveries.clear

      create(:comment, commentable: post, user: commenter, body: 'Nice fish')

      expect(deliveries.size).to eq(1)
      expect(deliveries.last.to).to eq([author.email])
      expect(deliveries.last.subject).to eq('💬 Reel Deal commented on your post')
      expect(deliveries.last.body.decoded).to include('Nice fish')
    end

    it 'does not email an author who opted out' do
      author.update!(email_enrolled: false)
      post
      deliveries.clear

      create(:comment, commentable: post, user: commenter)

      expect(deliveries).to be_empty
    end

    it 'does not email authors about their own comments' do
      post
      deliveries.clear

      create(:comment, commentable: post, user: author)

      expect(deliveries).to be_empty
    end

    it 'does not email anyone about a comment on a spot' do
      owner = create(:user)
      spot = create(:spot, :public, users: [owner])
      deliveries.clear

      create(:comment, commentable: spot, user: commenter)

      expect(deliveries).to be_empty
    end
  end

  describe 'following an angler' do
    let(:followed) { create(:user, email: 'me@example.com') }

    it 'emails them about their first follower only' do
      followed
      deliveries.clear

      create(:follow, followed: followed, follower: create(:user, display_name: 'Marlin Mike'))

      expect(subjects).to eq(["🎉 You've got your first follower on Spot2Fish!"])
      expect(deliveries.last.to).to eq([followed.email])
      expect(deliveries.last.body.decoded).to include('Marlin Mike')

      expect { create(:follow, followed: followed) }.not_to change(deliveries, :size)
    end

    it 'does not email an angler who opted out' do
      followed.update!(email_enrolled: false)
      deliveries.clear

      create(:follow, followed: followed)

      expect(deliveries).to be_empty
    end
  end

  describe 'confirming an email address' do
    it 'sends the welcome email on confirmation, not on signup' do
      user = create(:user, :unconfirmed, email: 'new.angler@example.com')
      expect(subjects).not_to include('Welcome to Spot2Fish!')
      deliveries.clear

      user.confirm

      expect(subjects).to eq(['Welcome to Spot2Fish!'])
      expect(deliveries.last.to).to eq(['new.angler@example.com'])
    end
  end
end
