# frozen_string_literal: true

# Who created the trip, so only they can delete it. Nullable: existing trips
# stay NULL (any member can still delete, as before) until
# `rake trips:backfill_creators` fills them in, and a deleted creator's trips
# fall back to NULL rather than blocking the account deletion.
#
# Safe on a live database: the index is built concurrently and the foreign key
# is added unvalidated, then validated in a separate statement, so neither step
# holds a long lock on trips or users. The statements that do need a brief
# exclusive lock (the column, the key) wait a few seconds at most for it and
# try again (DbIntegrity::SafeConstraints), so they cannot queue traffic on
# trips or users behind a long-running query.
#
# Safe to run again after a failure part-way: finished steps are skipped, and
# an INVALID index left by an interrupted build is dropped and rebuilt.
class AddCreatorToTrips < ActiveRecord::Migration[8.0]
  include DbIntegrity::SafeConstraints

  disable_ddl_transaction!

  def up
    with_lock_retries { add_column :trips, :creator_id, :bigint, if_not_exists: true }
    build_lookup_index :trips, :creator_id
    unless foreign_key_exists?(:trips, :users, column: :creator_id)
      with_lock_retries do
        add_foreign_key :trips, :users, column: :creator_id, on_delete: :nullify, validate: false
      end
    end
    with_lock_retries { validate_foreign_key :trips, :users, column: :creator_id }
  end

  def down
    with_lock_retries { remove_foreign_key :trips, :users, column: :creator_id, if_exists: true }
    remove_index :trips, :creator_id, algorithm: :concurrently, if_exists: true
    with_lock_retries { remove_column :trips, :creator_id, if_exists: true }
  end
end
