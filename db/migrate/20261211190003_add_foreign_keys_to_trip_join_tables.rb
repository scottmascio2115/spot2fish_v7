# frozen_string_literal: true

# spot_trips and trip_users had no foreign keys, so deleting a trip or a spot
# left its join rows behind (Trip and Spot declare no `dependent:` on them).
#
# Safe to run unattended on a database that holds such orphans. Each key is
# added NOT VALID (new writes are checked at once, no table scan under the
# lock), the existing orphans are removed, then the key is validated under a
# lock that does not block reads or writes. DELETES: every spot_trips row
# whose spot or trip no longer exists, and every trip_users row whose trip or
# user no longer exists. Those rows are already invisible to the app: every
# read goes through a join to the missing parent.
#
# ON DELETE CASCADE, because these are keyless join rows with no meaning once
# either side is gone, and because Trip#destroy / Spot#destroy do not remove
# them first — a plain (restricting) key would make those deletes start
# raising. User already declares `dependent: :delete_all` on trip_users.
#
# Not reversible for the deleted rows: `down` drops the keys only.
class AddForeignKeysToTripJoinTables < ActiveRecord::Migration[8.0]
  include DbIntegrity::SafeConstraints

  disable_ddl_transaction!

  KEYS = [
    %i[spot_trips spots spot_id],
    %i[spot_trips trips trip_id],
    %i[trip_users trips trip_id],
    %i[trip_users users user_id]
  ].freeze

  def up
    KEYS.each { |table, parent, column| enforce_foreign_key(table, parent, column:, on_delete: :cascade) }
  end

  def down
    KEYS.each { |table, parent, column| remove_foreign_key table, parent, column:, if_exists: true }
  end
end
