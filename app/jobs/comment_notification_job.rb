# frozen_string_literal: true

# Emails a post's author when someone comments on their post. Enqueued from
# Comment#notify_post_author.
class CommentNotificationJob
  include SuckerPunch::Job

  def perform(comment_id)
    EngagementMailer.new_comment(comment_id).deliver_now
  end
end
