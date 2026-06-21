# frozen_string_literal: true

# The Trophy Case: at most two trophies per species — one for the greatest
# eligible LENGTH, one for the greatest eligible WEIGHT (category enum). Each
# trophy points at the winning catch. The unique (fish_id, category) index is
# what makes awarding idempotent: re-running the award logic upserts the single
# holder row rather than piling up duplicates.
class CreateTrophies < ActiveRecord::Migration[8.0]
  def change
    create_table :trophies do |t|
      # "fish" is uncountable, so the catalog table is `fishes` (see Fish model).
      t.references :fish, null: false, foreign_key: { to_table: :fishes }
      t.references :catch, null: false, foreign_key: true
      t.integer :category, null: false

      t.timestamps
    end

    add_index :trophies, %i[fish_id category], unique: true
  end
end
