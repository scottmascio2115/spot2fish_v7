# frozen_string_literal: true

# AdminMetrics counts spots created today / this week (range on created_at) on
# every admin dashboard load and charts them by day.
class IndexSpotsOnCreatedAt < ActiveRecord::Migration[8.0]
  disable_ddl_transaction!

  def change
    add_index :spots, :created_at, algorithm: :concurrently, if_not_exists: true
  end
end
