# frozen_string_literal: true

# Per-type email opt-outs (EmailPreferences::TYPES, e.g. "winback") and when the
# win-back email was last sent. `email_enrolled` stays the global switch.
#
# Safe on a live table: both are metadata-only on Postgres 11+ (a constant
# default needs no rewrite), but each still takes a brief ACCESS EXCLUSIVE lock
# on users. It waits a few seconds at most and tries again
# (DbIntegrity::SafeConstraints), outside a DDL transaction so a retry is
# possible, and `if_not_exists` makes a re-run after a failed release a no-op.
class AddEmailPreferencesToUsers < ActiveRecord::Migration[8.0]
  include DbIntegrity::SafeConstraints

  disable_ddl_transaction!

  def up
    with_lock_retries do
      add_column :users, :email_opt_outs, :string, array: true, default: [], null: false, if_not_exists: true
    end
    with_lock_retries { add_column :users, :winback_email_sent_at, :datetime, if_not_exists: true }
  end

  def down
    with_lock_retries { remove_column :users, :winback_email_sent_at, if_exists: true }
    with_lock_retries { remove_column :users, :email_opt_outs, if_exists: true }
  end
end
