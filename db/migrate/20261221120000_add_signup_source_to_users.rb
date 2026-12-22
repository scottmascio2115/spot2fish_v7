# frozen_string_literal: true

# Where a new angler came from (S2F-163): one word from User::SIGNUP_SOURCES,
# set once at sign-up. Nullable, no default, no backfill: NULL means "not
# recorded", which is what every existing account reads. No index: only admin
# counts read it, over a small table.
#
# Safe on a live table: adding a nullable column with no default is
# metadata-only, but it still takes a brief ACCESS EXCLUSIVE lock on users. It
# waits a few seconds at most and tries again (DbIntegrity::SafeConstraints),
# outside a DDL transaction so a retry is possible, and `if_not_exists` makes a
# re-run after a failed release a no-op.
class AddSignupSourceToUsers < ActiveRecord::Migration[8.0]
  include DbIntegrity::SafeConstraints

  disable_ddl_transaction!

  def up
    with_lock_retries { add_column :users, :signup_source, :string, limit: 30, if_not_exists: true }
  end

  def down
    with_lock_retries { remove_column :users, :signup_source, if_exists: true }
  end
end
