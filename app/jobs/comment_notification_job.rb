# frozen_string_literal: true

# Emails a post's author when someone comments on their post. Enqueued from
# Comment#notify_post_author.
#
# Sends an email, so it only retries errors that mean nothing was sent (a retry
# after a half-finished delivery would send a second email); any other failure
# is reported to Sentry and dropped -- see ApplicationJob.
class CommentNotificationJob < ApplicationJob
  queue_as :default
  retry_transient(*MAIL_TRANSIENT_ERRORS)

  # The comment (or its post) was deleted before the email went out.
  discard_on ActiveRecord::RecordNotFound

  def perform(comment_id)
    EngagementMailer.new_comment(comment_id).deliver_now
  end
end
