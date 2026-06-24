# frozen_string_literal: true

# Tracks when each member was sent the one-off feature-announcement broadcast, so
# the send is idempotent: re-running the rake task (e.g. after a mid-batch error)
# skips anyone already delivered and never double-sends. NULL = not yet sent.
class AddFeatureAnnouncementSentAtToUsers < ActiveRecord::Migration[8.0]
  def change
    add_column :users, :feature_announcement_sent_at, :datetime
  end
end
