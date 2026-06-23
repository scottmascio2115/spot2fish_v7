# frozen_string_literal: true

class AddFounderToUsers < ActiveRecord::Migration[8.0]
  def change
    add_column :users, :founder, :boolean, default: false, null: false
    add_index :users, :founder
  end
end
