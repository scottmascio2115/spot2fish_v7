# frozen_string_literal: true

# Admin::DashboardController#new_users orders users by created_at DESC LIMIT 20,
# and AdminMetrics counts/group_by_day's users over created_at ranges on every
# dashboard load.
class IndexUsersOnCreatedAt < ActiveRecord::Migration[8.0]
  disable_ddl_transaction!

  def change
    add_index :users, :created_at, algorithm: :concurrently, if_not_exists: true
  end
end
