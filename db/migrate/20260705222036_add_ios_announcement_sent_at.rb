# frozen_string_literal: true

# Tracks when each recipient was sent the one-off iOS-app-announcement broadcast,
# so the send is idempotent: re-running the rake task (e.g. after a mid-batch
# error) skips anyone already delivered and never double-sends. Added to both
# users and email_prospects (leads) since the announcement goes to both pools.
# NULL = not yet sent. Mirrors users.feature_announcement_sent_at.
class AddIosAnnouncementSentAt < ActiveRecord::Migration[8.0]
  def change
    add_column :users, :ios_announcement_sent_at, :datetime
    add_column :email_prospects, :ios_announcement_sent_at, :datetime
  end
end
