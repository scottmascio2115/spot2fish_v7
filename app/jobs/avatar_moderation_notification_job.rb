# frozen_string_literal: true

# Emails a user that their avatar was removed by automated photo screening.
# Enqueued from ModeratePhotoJob when an unsafe avatar is purged.
class AvatarModerationNotificationJob
  include SuckerPunch::Job

  def perform(user_id)
    PhotoModerationMailer.avatar_removed(user_id).deliver_now
  rescue ActiveRecord::RecordNotFound
    # The user was removed before the notice went out — nothing to send.
    nil
  end
end
