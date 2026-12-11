# frozen_string_literal: true

# Emails a member when they pick up their very first follower. Enqueued from
# Follow#notify_first_follower.
#
# Sends an email, so it is never retried automatically (a second run would send
# a second email); a delivery failure is kept as a failed execution.
class FirstFollowerEmailJob < ApplicationJob
  queue_as :default

  # The follow was undone before the email went out.
  discard_on ActiveRecord::RecordNotFound

  def perform(follow_id)
    EngagementMailer.first_follower(follow_id).deliver_now
  end
end
