# frozen_string_literal: true

# Who created the trip, so only they can delete it. Nullable: existing trips
# stay NULL (any member can still delete, as before) until
# `rake trips:backfill_creators` fills them in, and a deleted creator's trips
# fall back to NULL rather than blocking the account deletion.
#
# Safe on a live database: the index is built concurrently and the foreign key
# is added unvalidated, then validated in a separate statement, so neither step
# holds a long lock on trips or users.
class AddCreatorToTrips < ActiveRecord::Migration[8.0]
  disable_ddl_transaction!

  def up
    add_column :trips, :creator_id, :bigint, if_not_exists: true
    add_index :trips, :creator_id, algorithm: :concurrently, if_not_exists: true
    unless foreign_key_exists?(:trips, :users, column: :creator_id)
      add_foreign_key :trips, :users, column: :creator_id, on_delete: :nullify, validate: false
    end
    validate_foreign_key :trips, :users, column: :creator_id
  end

  def down
    remove_foreign_key :trips, :users, column: :creator_id, if_exists: true
    remove_index :trips, :creator_id, algorithm: :concurrently, if_exists: true
    remove_column :trips, :creator_id, if_exists: true
  end
end
