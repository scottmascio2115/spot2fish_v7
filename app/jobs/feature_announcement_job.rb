# frozen_string_literal: true

# Sends the feature-announcement email to a single member. Enqueued one-per-user
# by the `email:feature_announcement` rake task.
class FeatureAnnouncementJob
  include SuckerPunch::Job

  def perform(user_id)
    FeatureAnnouncementMailer.announce(user_id).deliver_now
  end
end
