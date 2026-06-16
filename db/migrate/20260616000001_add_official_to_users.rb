# frozen_string_literal: true

class AddOfficialToUsers < ActiveRecord::Migration[8.0]
  def change
    add_column :users, :official, :boolean, default: false, null: false
    add_index :users, :official
  end
end
