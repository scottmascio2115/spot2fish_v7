# frozen_string_literal: true

# Devise :lockable — lock an account after repeated failed sign-ins.
#
# Safe on a live table: the three columns are nullable (failed_attempts has a
# constant default, which Postgres 11+ stores as metadata without rewriting
# the table; Devise treats NULL as 0 anyway), and the unique index is built
# concurrently. Without a wrapping transaction a failed run can leave some
# steps applied, so every step is `if_not_exists` and the migration can simply
# be run again.
#
# unlock_token stays NULL under the :time unlock strategy; the column and its
# index are there so switching to email unlock later needs no schema change.
class AddLockableToUsers < ActiveRecord::Migration[8.0]
  disable_ddl_transaction!

  def change
    add_column :users, :failed_attempts, :integer, default: 0, if_not_exists: true
    add_column :users, :unlock_token, :string, if_not_exists: true
    add_column :users, :locked_at, :datetime, if_not_exists: true
    add_index :users, :unlock_token, unique: true, algorithm: :concurrently, if_not_exists: true
  end
end
