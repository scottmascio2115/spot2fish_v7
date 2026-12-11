# frozen_string_literal: true

# A user owns a spot at most once. Nothing enforced that until now — UserSpot
# has no uniqueness validation — and a duplicate row double-lists the spot in
# every join through user_spots (feed pools, angler stats, admin counts).
#
# PREFLIGHT REQUIRED: this fails if duplicates exist. Run
# `rake db_integrity:preflight` against production first.
class AddUniqueIndexToUserSpots < ActiveRecord::Migration[8.0]
  disable_ddl_transaction!

  def change
    add_index :user_spots, %i[user_id spot_id], unique: true, algorithm: :concurrently, if_not_exists: true
  end
end
