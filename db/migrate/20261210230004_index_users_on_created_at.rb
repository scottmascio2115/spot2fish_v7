# frozen_string_literal: true

# Admin::DashboardController#new_users orders users by created_at DESC LIMIT 20,
# and AdminMetrics counts/group_by_day's users over created_at ranges on every
# dashboard load.
class IndexUsersOnCreatedAt < ActiveRecord::Migration[8.0]
  include DbIntegrity::SafeConstraints

  disable_ddl_transaction!

  # Safe to run again: a valid index is left alone, and an INVALID one left by
  # an interrupted build is dropped and rebuilt (`if_not_exists` alone would
  # accept it and record the migration as done).
  def up
    build_lookup_index :users, :created_at
  end

  def down
    remove_index :users, :created_at, algorithm: :concurrently, if_exists: true
  end
end
