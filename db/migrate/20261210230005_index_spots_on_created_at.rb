# frozen_string_literal: true

# AdminMetrics counts spots created today / this week (range on created_at) on
# every admin dashboard load and charts them by day.
class IndexSpotsOnCreatedAt < ActiveRecord::Migration[8.0]
  include DbIntegrity::SafeConstraints

  disable_ddl_transaction!

  # Safe to run again: a valid index is left alone, and an INVALID one left by
  # an interrupted build is dropped and rebuilt (`if_not_exists` alone would
  # accept it and record the migration as done).
  def up
    build_lookup_index :spots, :created_at
  end

  def down
    remove_index :spots, :created_at, algorithm: :concurrently, if_exists: true
  end
end
