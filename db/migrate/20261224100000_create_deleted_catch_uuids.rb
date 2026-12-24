# frozen_string_literal: true

# The UUIDs of catches an angler deleted or undid (S2F-205), so that a phone
# sending one again does not bring the catch back (ClientCatch). The release
# before this one never reads or writes the table.
#
# New, empty table: no default, no backfill, no change to any existing table.
# Rows go with their angler (ON DELETE CASCADE), and after 8 days
# (DeletedCatchUuid.prune!); the table stays small, so deleted_at has no index.
#
# Adding the foreign key takes a brief lock on users, so the create runs under
# a lock timeout and retries instead of queueing traffic behind a long-running
# query (DbIntegrity::SafeConstraints), outside a DDL transaction so a retry is
# possible.
class CreateDeletedCatchUuids < ActiveRecord::Migration[8.1]
  include DbIntegrity::SafeConstraints

  disable_ddl_transaction!

  def up
    with_lock_retries { create_deleted_catch_uuids }
  end

  def down
    with_lock_retries { drop_table :deleted_catch_uuids, if_exists: true }
  end

  private

  def create_deleted_catch_uuids
    create_table :deleted_catch_uuids, if_not_exists: true do |t|
      t.references :user, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.uuid :client_uuid, null: false
      t.datetime :deleted_at, null: false
      t.index %i[user_id client_uuid], unique: true
    end
  end
end
