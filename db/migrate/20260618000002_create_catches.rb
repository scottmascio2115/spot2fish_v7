# frozen_string_literal: true

# A logged catch: what an angler landed, where, and how. The table already
# exists in schema.rb (scaffolded ahead of the feature), so the create is
# guarded for idempotency. We also backfill the foreign keys the bare schema
# was missing, matching the FK constraints used elsewhere in the app.
class CreateCatches < ActiveRecord::Migration[8.0]
  def change
    unless table_exists?(:catches)
      create_table :catches do |t|
        t.references :user, null: false
        t.references :spot, null: false
        t.references :fish, null: false
        t.float :weight
        t.float :length
        t.string :bait_used
        t.datetime :caught_at, null: false
        t.string :weather_conditions
        t.text :notes
        t.boolean :public, default: false

        t.timestamps
      end

      add_index :catches, :caught_at
    end

    add_foreign_key :catches, :users unless foreign_key_exists?(:catches, :users)
    add_foreign_key :catches, :spots unless foreign_key_exists?(:catches, :spots)
    add_foreign_key :catches, :fishes, column: :fish_id unless foreign_key_exists?(:catches, :fishes)
  end
end
