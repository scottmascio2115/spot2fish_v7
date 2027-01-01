# frozen_string_literal: true

# Contract step of I-043 (Scott approved deleting these rows, 2026-12-17).
# trip_emails held addresses typed into the old trip form's Emails field;
# nothing has read them since invites were switched off, and since S2F-072
# no code writes them. Dropping the table deletes them for good.
#
# Runs outside a DDL transaction so the brief exclusive lock (on trip_emails,
# and on trips for its foreign key) is taken with a timeout and retried, and
# IF EXISTS makes a retried release a no-op. `down` brings the table back
# empty, as db/schema.rb had it: the rows cannot come back.
class DropTripEmails < ActiveRecord::Migration[8.1]
  include DbIntegrity::SafeConstraints

  disable_ddl_transaction!

  def up
    with_lock_retries { drop_table :trip_emails, if_exists: true }
  end

  def down
    with_lock_retries do
      create_table :trip_emails, if_not_exists: true do |t|
        t.string :email, null: false
        t.timestamps
        t.bigint :trip_id
        t.index :email
        t.index :trip_id
      end
      add_foreign_key :trip_emails, :trips, if_not_exists: true
    end
  end
end
