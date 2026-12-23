# frozen_string_literal: true

# A catch the phone named (S2F-200). `client_uuid` is the name the phone gave
# the fish, so sending it again finds the same catch; null for every catch
# saved without one. `sent_late` marks one that waited on the phone for
# signal; every existing catch reads false. The unique index is per angler:
# it is what stops two requests at the same moment from logging one fish
# twice, and Postgres ignores the rows without a UUID. No backfill.
#
# Safe on a live table: a nullable column and a constant default are
# metadata-only on Postgres (no table rewrite). Each ALTER waits a few seconds
# at most for its brief lock and tries again (DbIntegrity::SafeConstraints),
# the index builds concurrently, and every step is a no-op on a re-run after a
# failed release. Code still running the previous release never names either
# column, and the default fills sent_late on that code's inserts.
class AddClientUuidAndSentLateToCatches < ActiveRecord::Migration[8.0]
  include DbIntegrity::SafeConstraints

  disable_ddl_transaction!

  INDEX = 'index_catches_on_user_id_and_client_uuid'

  def up
    with_lock_retries { add_column :catches, :client_uuid, :uuid, if_not_exists: true }
    with_lock_retries { add_column :catches, :sent_late, :boolean, default: false, null: false, if_not_exists: true }
    build_unique_index(:catches, %i[user_id client_uuid], name: INDEX) do
      # Nothing to clean: every client_uuid is null until this release runs.
    end
  end

  def down
    remove_index :catches, name: INDEX, algorithm: :concurrently, if_exists: true
    with_lock_retries { remove_column :catches, :sent_late, if_exists: true }
    with_lock_retries { remove_column :catches, :client_uuid, if_exists: true }
  end
end
