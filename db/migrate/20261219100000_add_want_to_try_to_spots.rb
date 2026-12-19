# frozen_string_literal: true

# "Want to try" (S2F-083): the owner's mark for a saved spot they have not
# fished yet. Boolean, default false, not null; every existing spot reads
# false. No backfill. No index: the My Spots filter runs over one angler's own
# spots, and the admin count (S2F-085) scans a small table.
#
# Safe on a live table: a constant default is metadata-only on Postgres (no
# table rewrite), but adding the column still takes a brief ACCESS EXCLUSIVE
# lock on spots. It waits a few seconds at most and tries again
# (DbIntegrity::SafeConstraints), outside a DDL transaction so a retry is
# possible, and `if_not_exists` makes a re-run after a failed release a no-op.
# Code still running the previous release never names the column, and the
# default fills it on that code's inserts.
class AddWantToTryToSpots < ActiveRecord::Migration[8.0]
  include DbIntegrity::SafeConstraints

  disable_ddl_transaction!

  def up
    with_lock_retries { add_column :spots, :want_to_try, :boolean, default: false, null: false, if_not_exists: true }
  end

  def down
    with_lock_retries { remove_column :spots, :want_to_try, if_exists: true }
  end
end
