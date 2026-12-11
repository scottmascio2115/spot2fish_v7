# frozen_string_literal: true

# Emails a user that their avatar was removed by automated photo screening.
# Enqueued from ModeratePhotoJob when an unsafe avatar is purged.
#
# Sends an email, so it only retries errors that mean nothing was sent (a retry
# after a half-finished delivery would send a second email); any other failure
# is reported to Sentry and dropped -- see ApplicationJob.
class AvatarModerationNotificationJob < ApplicationJob
  queue_as :default
  retry_transient(*MAIL_TRANSIENT_ERRORS)

  def perform(user_id)
    PhotoModerationMailer.avatar_removed(user_id).deliver_now
  rescue ActiveRecord::RecordNotFound
    # The user was removed before the notice went out — nothing to send.
    nil
  end
end
