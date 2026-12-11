# frozen_string_literal: true

# Checks the existing rows against the foreign keys added NOT VALID in the
# previous migration. Validation takes only a SHARE UPDATE EXCLUSIVE lock, so
# reads and writes continue while it scans.
#
# PREFLIGHT REQUIRED: this fails if orphaned join rows exist. Run
# `rake db_integrity:preflight` against production first.
class ValidateForeignKeysOnTripJoinTables < ActiveRecord::Migration[8.0]
  def up
    validate_foreign_key :spot_trips, :spots
    validate_foreign_key :spot_trips, :trips
    validate_foreign_key :trip_users, :trips
    validate_foreign_key :trip_users, :users
  end

  def down
    # Nothing to undo: a validated key is dropped by rolling back the
    # migration that added it.
  end
end
