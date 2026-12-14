# frozen_string_literal: true

# How a catch was logged (S2F-040): 'bite_mode' for a catch made by bite mode
# (BiteModeController#create), NULL for the normal form and for every catch
# logged before this column existed (no backfill: they count as form catches).
# Read only by AdminMetrics#bite_mode_stats for the admin Bite mode panel.
# Nullable, no default, no index: the panel's query is bounded by the
# existing (user_id, created_at) index on catches.
#
# Safe on a live table: adding a nullable column with no default is
# metadata-only, but it still takes a brief ACCESS EXCLUSIVE lock on catches.
# It waits a few seconds at most and tries again
# (DbIntegrity::SafeConstraints), outside a DDL transaction so a retry is
# possible, and `if_not_exists` makes a re-run after a failed release a no-op.
class AddLoggedViaToCatches < ActiveRecord::Migration[8.0]
  include DbIntegrity::SafeConstraints

  disable_ddl_transaction!

  def up
    with_lock_retries { add_column :catches, :logged_via, :string, if_not_exists: true }
  end

  def down
    with_lock_retries { remove_column :catches, :logged_via, if_exists: true }
  end
end
