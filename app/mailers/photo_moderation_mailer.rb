# frozen_string_literal: true

# Notifies a user that their profile photo was removed because automated image
# screening (Azure Content Safety) deemed it inappropriate. Fired from
# ModeratePhotoJob when a non-reportable avatar is auto-purged, via
# AvatarModerationNotificationJob.
class PhotoModerationMailer < ApplicationMailer
  def avatar_removed(user_id)
    @recipient = User.find(user_id)
    unsubscribable(@recipient)
    mail(to: @recipient.email, subject: 'Your profile photo on Spot2Fish was removed')
  end
end
