# frozen_string_literal: true

# Emails a member when they pick up their very first follower. Enqueued from
# Follow#notify_first_follower.
#
# Sends an email, so it only retries errors that mean nothing was sent (a retry
# after a half-finished delivery would send a second email); any other failure
# is reported to Sentry and dropped -- see ApplicationJob.
class FirstFollowerEmailJob < ApplicationJob
  queue_as :default
  retry_transient(*MAIL_TRANSIENT_ERRORS)

  # The follow was undone before the email went out.
  discard_on ActiveRecord::RecordNotFound

  def perform(follow_id)
    EngagementMailer.first_follower(follow_id).deliver_now
  end
end
