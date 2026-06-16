# frozen_string_literal: true

class AddSeedKeyToSpots < ActiveRecord::Migration[8.0]
  def change
    add_column :spots, :seed_key, :string
    add_index :spots, :seed_key, unique: true
  end
end
