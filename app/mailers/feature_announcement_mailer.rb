# frozen_string_literal: true

# One-off broadcast to existing members announcing the new social/AI features.
# Sent in bulk via the `email:feature_announcement` rake task (one
# FeatureAnnouncementJob per opted-in member), or previewed to an admin from the
# dashboard.
class FeatureAnnouncementMailer < ApplicationMailer
  def announce(user_id)
    @user = User.find(user_id)
    mail(to: @user.email, subject: "🎣 What's new on Spot2Fish — meet your crew")
  end
end

# FeatureAnnouncementMailer.announce(1).deliver_now
