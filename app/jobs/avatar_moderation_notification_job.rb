# frozen_string_literal: true

# Emails a user that their avatar was removed by automated photo screening.
# Enqueued from ModeratePhotoJob when an unsafe avatar is purged.
#
# Sends an email, so it is never retried automatically (a second run would send
# a second email); a delivery failure is kept as a failed execution.
class AvatarModerationNotificationJob < ApplicationJob
  queue_as :default

  def perform(user_id)
    PhotoModerationMailer.avatar_removed(user_id).deliver_now
  rescue ActiveRecord::RecordNotFound
    # The user was removed before the notice went out — nothing to send.
    nil
  end
end
