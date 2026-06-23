# frozen_string_literal: true

class AddSeedKeyToPosts < ActiveRecord::Migration[8.0]
  def change
    add_column :posts, :seed_key, :string
    add_index :posts, :seed_key, unique: true
  end
end
