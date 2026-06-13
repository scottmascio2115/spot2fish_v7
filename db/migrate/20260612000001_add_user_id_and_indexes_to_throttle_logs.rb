# frozen_string_literal: true

class AddUserIdAndIndexesToThrottleLogs < ActiveRecord::Migration[8.0]
  def change
    add_column :throttle_logs, :user_id, :bigint

    # The daily-usage counts query by (user_id, timestamp) for signed-in users
    # and (ip, path, timestamp) for guests; index both to avoid full scans.
    add_index :throttle_logs, %i[user_id timestamp]
    add_index :throttle_logs, %i[ip path timestamp]
    add_index :throttle_logs, :timestamp
  end
end
