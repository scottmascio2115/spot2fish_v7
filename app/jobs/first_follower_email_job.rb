# frozen_string_literal: true

# Emails a member when they pick up their very first follower. Enqueued from
# Follow#notify_first_follower.
class FirstFollowerEmailJob
  include SuckerPunch::Job

  def perform(follow_id)
    EngagementMailer.first_follower(follow_id).deliver_now
  end
end
