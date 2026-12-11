# frozen_string_literal: true

# A spot is on a trip at most once and a user is on a trip at most once. Both
# are keyless join tables with no validation, and a repeat trip invite used to
# insert a second trip_users row (AddUserToTrip now skips anglers already on
# the trip).
#
# Safe to run unattended on a database that already holds duplicates: they are
# removed first. DELETES: for each (trip_id, spot_id) in spot_trips and each
# (trip_id, user_id) in trip_users held by more than one row, every row except
# one. These tables have exactly two columns — no id, timestamps, role or flag
# — so the copies are identical in every column and which one survives makes
# no difference; the row at the lowest ctid (physical address) is kept so the
# choice is still deterministic.
#
# Not reversible for the deleted rows: `down` drops the indexes only.
class AddUniqueIndexesToTripJoinTables < ActiveRecord::Migration[8.0]
  include DbIntegrity::SafeConstraints

  disable_ddl_transaction!

  INDEXES = {
    spot_trips: %w[trip_id spot_id],
    trip_users: %w[trip_id user_id]
  }.freeze

  def self.index_name(table, columns) = "index_#{table}_on_#{columns.join('_and_')}"

  def up
    INDEXES.each do |table, columns|
      build_unique_index(table, columns, name: self.class.index_name(table, columns)) do
        delete_duplicates(table, columns)
      end
    end
  end

  def down
    INDEXES.each do |table, columns|
      remove_index table, name: self.class.index_name(table, columns), algorithm: :concurrently, if_exists: true
    end
  end
end
