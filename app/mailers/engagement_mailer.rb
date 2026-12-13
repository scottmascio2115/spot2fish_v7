# frozen_string_literal: true

# Timely transactional nudges that pull a member back into the app when something
# social happens to them. Fired from model callbacks (see Follow#notify_first_follower
# and Comment#notify_post_author) via background jobs.
class EngagementMailer < ApplicationMailer
  def first_follower(follow_id)
    @follow    = Follow.find(follow_id)
    @recipient = @follow.followed
    @follower  = @follow.follower
    unsubscribable(@recipient)
    mail(to: @recipient.email, subject: "🎉 You've got your first follower on Spot2Fish!")
  end

  def new_comment(comment_id)
    @comment   = Comment.find(comment_id)
    @post      = @comment.commentable # Post (posts-only scope)
    @recipient = @post.user
    @commenter = @comment.user
    unsubscribable(@recipient)
    mail(to: @recipient.email, subject: "💬 #{@commenter.name} commented on your post")
  end
end
