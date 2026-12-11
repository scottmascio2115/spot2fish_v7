# frozen_string_literal: true

# AddUserToTrip resolves an invited address with TripEmail.find_by(email:),
# which had no index to use. Non-unique: the same address can be invited to
# several trips.
class IndexTripEmailsOnEmail < ActiveRecord::Migration[8.0]
  disable_ddl_transaction!

  def change
    add_index :trip_emails, :email, algorithm: :concurrently, if_not_exists: true
  end
end
