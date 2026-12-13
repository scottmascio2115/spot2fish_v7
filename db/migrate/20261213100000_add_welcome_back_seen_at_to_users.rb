# frozen_string_literal: true

# When the angler was last welcomed back after a lapse (WelcomeBack#mark_seen!),
# so the welcome-back card shows once per return. Nullable, no default, no
# backfill: every existing user starts with NULL ("never welcomed"). No index:
# it is only read for the current user's own row.
#
# Safe on a live table: adding a nullable column with no default is
# metadata-only, but it still takes a brief ACCESS EXCLUSIVE lock on users. It
# waits a few seconds at most and tries again (DbIntegrity::SafeConstraints),
# outside a DDL transaction so a retry is possible, and `if_not_exists` makes a
# re-run after a failed release a no-op.
class AddWelcomeBackSeenAtToUsers < ActiveRecord::Migration[8.0]
  include DbIntegrity::SafeConstraints

  disable_ddl_transaction!

  def up
    with_lock_retries { add_column :users, :welcome_back_seen_at, :datetime, if_not_exists: true }
  end

  def down
    with_lock_retries { remove_column :users, :welcome_back_seen_at, if_exists: true }
  end
end
