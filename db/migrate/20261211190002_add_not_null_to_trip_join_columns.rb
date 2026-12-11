# frozen_string_literal: true

# spot_trips and trip_users are keyless join tables whose two columns were
# nullable. A row with either side missing joins nothing and is unreachable
# from the app (`belongs_to` is required on both models, so only raw SQL or
# very old code could have written one).
#
# Safe to run unattended on a database that holds such rows. DELETES: every
# spot_trips row with a NULL spot_id or trip_id, and every trip_users row with
# a NULL trip_id or user_id. New NULLs are blocked before the delete, so none
# can slip in behind it.
#
# trip_emails.trip_id stays nullable on purpose: those rows hold invited
# addresses, not bare join data, and this change leaves them alone.
#
# Not reversible for the deleted rows: `down` makes the columns nullable again.
class AddNotNullToTripJoinColumns < ActiveRecord::Migration[8.0]
  include DbIntegrity::SafeConstraints

  disable_ddl_transaction!

  COLUMNS = {
    spot_trips: %i[spot_id trip_id],
    trip_users: %i[trip_id user_id]
  }.freeze

  def up
    COLUMNS.each do |table, columns|
      columns.each { |column| enforce_not_null(table, column) }
    end
  end

  def down
    COLUMNS.each do |table, columns|
      columns.each { |column| change_column_null table, column, true }
    end
  end
end
