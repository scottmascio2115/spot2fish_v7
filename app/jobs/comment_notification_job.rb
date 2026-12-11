# frozen_string_literal: true

# Emails a post's author when someone comments on their post. Enqueued from
# Comment#notify_post_author.
#
# Sends an email, so it is never retried automatically (a second run would send
# a second email); a delivery failure is kept as a failed execution.
class CommentNotificationJob < ApplicationJob
  queue_as :default

  # The comment (or its post) was deleted before the email went out.
  discard_on ActiveRecord::RecordNotFound

  def perform(comment_id)
    EngagementMailer.new_comment(comment_id).deliver_now
  end
end
