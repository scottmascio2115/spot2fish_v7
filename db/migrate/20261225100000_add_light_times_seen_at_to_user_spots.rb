# frozen_string_literal: true

# When this angler was last recorded as shown "Light and moon" on this spot's
# page (LightTimes.mark_shown!, S2F-221), for the admin panel's count of
# anglers shown it. Nullable, no default, no backfill: every existing row
# starts with NULL ("never shown"). No index: the admin panel counts it over
# user_spots, which is small, once per dashboard load.
#
# Safe on a live table: adding a nullable column with no default is
# metadata-only, but it still takes a brief ACCESS EXCLUSIVE lock on
# user_spots. It waits a few seconds at most and tries again
# (DbIntegrity::SafeConstraints), outside a DDL transaction so a retry is
# possible, and `if_not_exists` makes a re-run after a failed release a no-op.
class AddLightTimesSeenAtToUserSpots < ActiveRecord::Migration[8.0]
  include DbIntegrity::SafeConstraints

  disable_ddl_transaction!

  def up
    with_lock_retries { add_column :user_spots, :light_times_seen_at, :datetime, if_not_exists: true }
  end

  def down
    with_lock_retries { remove_column :user_spots, :light_times_seen_at, if_exists: true }
  end
end
