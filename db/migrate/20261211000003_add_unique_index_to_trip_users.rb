# frozen_string_literal: true

# A user is on a trip at most once (keyless join table, no validation).
# AddUserToTrip now skips anglers who are already on the trip, so a repeat
# invite no longer tries to insert a second row.
#
# PREFLIGHT REQUIRED: this fails if duplicates exist. Run
# `rake db_integrity:preflight` against production first.
class AddUniqueIndexToTripUsers < ActiveRecord::Migration[8.0]
  disable_ddl_transaction!

  def change
    add_index :trip_users, %i[trip_id user_id], unique: true, algorithm: :concurrently, if_not_exists: true
  end
end
