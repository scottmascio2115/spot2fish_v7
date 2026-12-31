# frozen_string_literal: true

# When the angler last opened a season page, "Your 2026 on the water"
# (SeasonReview.mark_shown!, S2F-241), for the admin Season review panel's
# count of anglers who opened it. Nullable, no default, no backfill: every
# existing user starts with NULL ("never opened"). No index: the admin panel
# counts it over the users table, which is small, once per dashboard load.
#
# Safe on a live table: adding a nullable column with no default is
# metadata-only, but it still takes a brief ACCESS EXCLUSIVE lock on users. It
# waits a few seconds at most and tries again (DbIntegrity::SafeConstraints),
# outside a DDL transaction so a retry is possible, and `if_not_exists` makes a
# re-run after a failed release a no-op.
class AddSeasonReviewSeenAtToUsers < ActiveRecord::Migration[8.0]
  include DbIntegrity::SafeConstraints

  disable_ddl_transaction!

  def up
    with_lock_retries { add_column :users, :season_review_seen_at, :datetime, if_not_exists: true }
  end

  def down
    with_lock_retries { remove_column :users, :season_review_seen_at, if_exists: true }
  end
end
