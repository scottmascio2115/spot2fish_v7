# frozen_string_literal: true

# One-off broadcast to existing members announcing the new social/AI features.
# Sent in bulk via the `email:feature_announcement` rake task
# (FeatureAnnouncementBroadcast, one shared SMTP connection), or previewed to an
# admin from the dashboard.
class FeatureAnnouncementMailer < ApplicationMailer
  def announce(user_id)
    @user = User.find(user_id)
    # Embed the logo inline (CID) so it renders without a configured asset_host.
    attachments.inline['logo_black.png'] =
      Rails.root.join('app/assets/images/logo_black.png').read
    unsubscribable(@user)
    mail(to: @user.email, subject: "🎣 What's new on Spot2Fish — meet your crew")
  end
end

# FeatureAnnouncementMailer.announce(1).deliver_now
