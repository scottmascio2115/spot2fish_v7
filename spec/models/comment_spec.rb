# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Comment, type: :model do
  # Engagement mail is switched off in the test environment
  # (config.x.engagement_mail), so each example creates its post and users with
  # it off, then turns it on only for the comment it asserts on (user creation
  # would otherwise enqueue welcome-email jobs).
  describe 'post-author notification' do
    it "emails a post's author when someone else comments" do
      post      = create(:post)
      commenter = create(:user)

      allow(ApplicationRecord).to receive(:engagement_mail_enabled?).and_return(true)
      expect { create(:comment, commentable: post, user: commenter) }.to have_enqueued_job(CommentNotificationJob)
    end

    it 'does not email you when you comment on your own post' do
      post = create(:post)

      allow(ApplicationRecord).to receive(:engagement_mail_enabled?).and_return(true)
      expect { create(:comment, commentable: post, user: post.user) }.not_to have_enqueued_job(CommentNotificationJob)
    end

    it 'does not email for comments on a spot' do
      spot      = create(:spot)
      commenter = create(:user)

      allow(ApplicationRecord).to receive(:engagement_mail_enabled?).and_return(true)
      expect { create(:comment, commentable: spot, user: commenter) }.not_to have_enqueued_job(CommentNotificationJob)
    end

    it 'does not email an author who opted out of emails' do
      post      = create(:post, user: create(:user, email_enrolled: false))
      commenter = create(:user)

      allow(ApplicationRecord).to receive(:engagement_mail_enabled?).and_return(true)
      expect { create(:comment, commentable: post, user: commenter) }.not_to have_enqueued_job(CommentNotificationJob)
    end
  end

  it 'is valid with a body, a post, and a user' do
    expect(build(:comment, body: 'Nice catch!')).to be_valid
  end

  it 'is invalid without a body' do
    comment = build(:comment, body: nil)
    expect(comment).not_to be_valid
    expect(comment.errors[:body]).to include("can't be blank")
  end

  it 'is invalid when the body is too long' do
    expect(build(:comment, body: 'a' * 1001)).not_to be_valid
  end

  it 'destroys dependent likes when destroyed' do
    comment = create(:comment)
    create(:like, likeable: comment)
    expect { comment.destroy }.to change(Like, :count).by(-1)
  end

  it 'is destroyed when its commentable is destroyed' do
    comment = create(:comment)
    expect { comment.commentable.destroy }.to change(Comment, :count).by(-1)
  end

  it 'can be attached to a spot' do
    comment = create(:comment, :on_spot)
    expect(comment.commentable).to be_a(Spot)
    expect { comment.commentable.destroy }.to change(Comment, :count).by(-1)
  end

  describe 'reporting (Reportable)' do
    it 'is under review once reported and excluded from .not_under_review' do
      comment = create(:comment)
      create(:report, reportable: comment)

      expect(comment).to be_under_review
      expect(Comment.not_under_review).not_to include(comment)
    end

    it 'reappears in .not_under_review once its reports are resolved' do
      comment = create(:comment)
      report = create(:report, reportable: comment)
      report.update!(status: :dismissed)

      expect(comment.reload).not_to be_under_review
      expect(Comment.not_under_review).to include(comment)
    end
  end

  describe '.most_liked' do
    it 'orders by like count descending' do
      post = create(:post)
      popular = create(:comment, commentable: post)
      quiet = create(:comment, commentable: post)
      create_list(:like, 2, likeable: popular)
      create(:like, likeable: quiet)

      expect(post.comments.most_liked).to eq([popular, quiet])
    end

    it 'breaks ties by newest first' do
      post = create(:post)
      older = create(:comment, commentable: post, created_at: 2.hours.ago)
      newer = create(:comment, commentable: post, created_at: 1.minute.ago)

      expect(post.comments.most_liked).to eq([newer, older])
    end
  end
end
