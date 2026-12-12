# frozen_string_literal: true

# AddUserToTrip resolves an invited address with TripEmail.find_by(email:),
# which had no index to use. Non-unique: the same address can be invited to
# several trips.
class IndexTripEmailsOnEmail < ActiveRecord::Migration[8.0]
  include DbIntegrity::SafeConstraints

  disable_ddl_transaction!

  # Safe to run again: a valid index is left alone, and an INVALID one left by
  # an interrupted build is dropped and rebuilt (`if_not_exists` alone would
  # accept it and record the migration as done).
  def up
    build_lookup_index :trip_emails, :email
  end

  def down
    remove_index :trip_emails, :email, algorithm: :concurrently, if_exists: true
  end
end
