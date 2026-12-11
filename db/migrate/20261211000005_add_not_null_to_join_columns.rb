# frozen_string_literal: true

# Columns the models already require (`belongs_to` is required by default,
# EmailProspect validates email presence) but the database allowed to be NULL.
#
# SET NOT NULL scans the table under an ACCESS EXCLUSIVE lock. That is fine for
# small tables, which these are assumed to be (well under ~100k rows each —
# the preflight prints the real row counts). For a large table use the
# check-constraint pattern instead (ADD CONSTRAINT ... NOT VALID, VALIDATE,
# then SET NOT NULL).
#
# PREFLIGHT REQUIRED: this fails if NULLs exist. Run
# `rake db_integrity:preflight` against production first.
class AddNotNullToJoinColumns < ActiveRecord::Migration[8.0]
  COLUMNS = {
    spot_trips: %i[spot_id trip_id],
    trip_users: %i[trip_id user_id],
    trip_emails: %i[trip_id],
    email_prospects: %i[email]
  }.freeze

  def change
    COLUMNS.each do |table, columns|
      columns.each { |column| change_column_null table, column, false }
    end
  end
end
