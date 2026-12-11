# frozen_string_literal: true

# spot_trips and trip_users had no foreign keys, so deleting a trip or a spot
# left its join rows behind (Trip and Spot declare no `dependent:` on them).
#
# Added NOT VALID here (`validate: false`): new writes are checked immediately
# and the brief lock does not wait on a table scan. Existing rows are checked
# by the next migration.
#
# ON DELETE CASCADE, because these are keyless join rows with no meaning once
# either side is gone, and because Trip#destroy / Spot#destroy do not remove
# them first — a plain (restricting) key would make those deletes start
# raising. User already declares `dependent: :delete_all` on trip_users.
class AddForeignKeysToTripJoinTables < ActiveRecord::Migration[8.0]
  def change
    add_foreign_key :spot_trips, :spots, on_delete: :cascade, validate: false
    add_foreign_key :spot_trips, :trips, on_delete: :cascade, validate: false
    add_foreign_key :trip_users, :trips, on_delete: :cascade, validate: false
    add_foreign_key :trip_users, :users, on_delete: :cascade, validate: false
  end
end
