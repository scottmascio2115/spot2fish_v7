# frozen_string_literal: true

# A spot belongs to a trip at most once (keyless join table, no validation).
#
# PREFLIGHT REQUIRED: this fails if duplicates exist. Run
# `rake db_integrity:preflight` against production first.
class AddUniqueIndexToSpotTrips < ActiveRecord::Migration[8.0]
  disable_ddl_transaction!

  def change
    add_index :spot_trips, %i[trip_id spot_id], unique: true, algorithm: :concurrently, if_not_exists: true
  end
end
