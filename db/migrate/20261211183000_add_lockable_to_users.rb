# frozen_string_literal: true

# Devise :lockable — pause password sign-in after repeated failed attempts.
#
# Safe to run unattended on a live table:
#   * Both statements are metadata-only on Postgres 11+ (a nullable column, and
#     a NOT NULL column with a constant default): no table rewrite, no scan.
#   * They still need a brief exclusive lock on users. lock_timeout makes the
#     migration give up instead of queueing behind a long-running query, where
#     it would stall every request that touches users. Giving up fails the
#     release cleanly: the DDL transaction rolls back, the old code keeps
#     serving, and the next deploy simply runs it again.
#   * Old code ignores the new columns, so it runs before the new code starts.
#
# No unlock_token column: locks clear by time (or a completed password reset),
# never by an emailed unlock link.
class AddLockableToUsers < ActiveRecord::Migration[8.0]
  def up
    execute "SET LOCAL lock_timeout = '10s'"
    add_column :users, :failed_attempts, :integer, default: 0, null: false, if_not_exists: true
    add_column :users, :locked_at, :datetime, if_not_exists: true
  end

  def down
    execute "SET LOCAL lock_timeout = '10s'"
    remove_column :users, :locked_at, if_exists: true
    remove_column :users, :failed_attempts, if_exists: true
  end
end
