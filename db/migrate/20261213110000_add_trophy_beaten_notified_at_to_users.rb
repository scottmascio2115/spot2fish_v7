# frozen_string_literal: true

# When the angler was last told another angler beat one of their Trophy Case
# records, so that notice goes out at most once a day (S2F-032 claims it
# atomically by primary key). Nullable, no default, no backfill: every
# existing user starts with NULL ("never notified"). No index: it is only
# read and written through the user's own row.
#
# Safe on a live table: adding a nullable column with no default is
# metadata-only, but it still takes a brief ACCESS EXCLUSIVE lock on users. It
# waits a few seconds at most and tries again (DbIntegrity::SafeConstraints),
# outside a DDL transaction so a retry is possible, and `if_not_exists` makes a
# re-run after a failed release a no-op.
class AddTrophyBeatenNotifiedAtToUsers < ActiveRecord::Migration[8.0]
  include DbIntegrity::SafeConstraints

  disable_ddl_transaction!

  def up
    with_lock_retries { add_column :users, :trophy_beaten_notified_at, :datetime, if_not_exists: true }
  end

  def down
    with_lock_retries { remove_column :users, :trophy_beaten_notified_at, if_exists: true }
  end
end
