# frozen_string_literal: true

# Moderation tombstone: set when an admin removes a trophy this catch held, so
# TrophyAwarder stops re-awarding it. Null for every existing catch.
#
# Safe on a live table: a nullable column with no default is metadata-only (no
# rewrite, no scan), but it still needs a brief ACCESS EXCLUSIVE lock on
# catches. Without a lock timeout it would queue behind any long-running query
# on the table and every request touching catches would queue behind it. So it
# waits a few seconds at most and tries again (DbIntegrity::SafeConstraints),
# outside a DDL transaction so that a retry is possible, and `if_not_exists`
# makes a re-run after a failed release a no-op.
class AddTrophyRevokedAtToCatches < ActiveRecord::Migration[8.0]
  include DbIntegrity::SafeConstraints

  disable_ddl_transaction!

  def up
    with_lock_retries { add_column :catches, :trophy_revoked_at, :datetime, if_not_exists: true }
  end

  def down
    with_lock_retries { remove_column :catches, :trophy_revoked_at, if_exists: true }
  end
end
