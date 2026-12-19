# frozen_string_literal: true

# Bite reports (S2F-089): how a spot fished, in one of four words, with an
# optional short note and ice thickness. Nothing reads the table until
# S2F-090/S2F-091, so the release before this one simply never sees it.
#
# New, empty table: no default, no backfill, no change to any existing table.
# Rows go with their spot and with their angler (ON DELETE CASCADE; the models'
# `dependent: :destroy` runs first so the moderation reports go too).
#
# Adding the two foreign keys takes a brief lock on spots and users, so the
# create runs under a lock timeout and retries instead of queueing traffic
# behind a long-running query (DbIntegrity::SafeConstraints), outside a DDL
# transaction so a retry is possible.
class CreateSpotReports < ActiveRecord::Migration[8.0]
  include DbIntegrity::SafeConstraints

  disable_ddl_transaction!

  def up
    with_lock_retries { create_spot_reports }
  end

  def down
    with_lock_retries { drop_table :spot_reports, if_exists: true }
  end

  private

  def create_spot_reports
    create_table :spot_reports, if_not_exists: true do |t|
      t.references :spot, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :user, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.integer :bite, null: false
      t.string :note, limit: 140
      t.decimal :ice_thickness_in, precision: 4, scale: 1
      t.timestamps
      t.index %i[spot_id created_at]
      t.index %i[user_id created_at]
    end
  end
end
