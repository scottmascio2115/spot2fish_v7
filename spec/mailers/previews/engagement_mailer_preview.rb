# frozen_string_literal: true

class EngagementMailerPreview < ActionMailer::Preview
  def first_follower
    EngagementMailer.first_follower(Follow.first.id)
  end

  def new_comment
    comment = Comment.where(commentable_type: 'Post').first
    EngagementMailer.new_comment(comment.id)
  end
end

# http://localhost:3000/rails/mailers
