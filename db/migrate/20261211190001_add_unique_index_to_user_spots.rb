# frozen_string_literal: true

# A user owns a spot at most once. Nothing enforced that until now — UserSpot
# has no uniqueness validation — and a duplicate row double-lists the spot in
# every join through user_spots (feed pools, angler stats, admin counts).
#
# Safe to run unattended on a database that already holds duplicates: they are
# removed first. DELETES: for each (user_id, spot_id) held by more than one
# row, every row except the one with the lowest id. The copies differ only in
# id and timestamps, so the keep rule is "the original": the lowest id is the
# row written first, which keeps the earliest created_at.
#
# Not reversible for the deleted rows: `down` drops the index only.
class AddUniqueIndexToUserSpots < ActiveRecord::Migration[8.0]
  include DbIntegrity::SafeConstraints

  disable_ddl_transaction!

  INDEX = 'index_user_spots_on_user_id_and_spot_id'

  def up
    build_unique_index(:user_spots, %i[user_id spot_id], name: INDEX) do
      delete_duplicates(:user_spots, %w[user_id spot_id], key: 'id')
    end
  end

  def down
    remove_index :user_spots, name: INDEX, algorithm: :concurrently, if_exists: true
  end
end
