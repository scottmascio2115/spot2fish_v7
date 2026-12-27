# frozen_string_literal: true

# When the note asking anglers to check their shared catches had nothing more to
# tell this one (ShareRecheck, S2F-172): they dismissed it, or no longer shared
# a catch from before the fix. Nullable, no default, no backfill: every existing
# user starts with NULL ("not settled yet"). No index: it is only read from the
# signed-in user's own row.
#
# Safe on a live table: adding a nullable column with no default is
# metadata-only, but it still takes a brief ACCESS EXCLUSIVE lock on users. It
# waits a few seconds at most and tries again (DbIntegrity::SafeConstraints),
# outside a DDL transaction so a retry is possible, and `if_not_exists` makes a
# re-run after a failed release a no-op.
class AddShareRecheckDoneAtToUsers < ActiveRecord::Migration[8.0]
  include DbIntegrity::SafeConstraints

  disable_ddl_transaction!

  def up
    with_lock_retries { add_column :users, :share_recheck_done_at, :datetime, if_not_exists: true }
  end

  def down
    with_lock_retries { remove_column :users, :share_recheck_done_at, if_exists: true }
  end
end
