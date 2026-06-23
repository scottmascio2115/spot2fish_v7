# frozen_string_literal: true

class AddVisibilityToSpots < ActiveRecord::Migration[8.0]
  def up
    add_column :spots, :visibility, :integer, default: 0, null: false
    add_index :spots, :visibility

    # Backfill from the legacy boolean flags before dropping them.
    # visibility enum: private_spot=0, shared=1, public_spot=2
    execute <<~SQL.squish
      UPDATE spots SET visibility = 2 WHERE public = true
    SQL

    remove_column :spots, :private
    remove_column :spots, :public
  end

  def down
    add_column :spots, :private, :boolean, default: true
    add_column :spots, :public, :boolean, default: false
    execute <<~SQL.squish
      UPDATE spots SET public = true, private = false WHERE visibility = 2
    SQL
    remove_index :spots, :visibility
    remove_column :spots, :visibility
  end
end
