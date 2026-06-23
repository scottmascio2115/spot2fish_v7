# frozen_string_literal: true

class AddSmokeTestToUsers < ActiveRecord::Migration[8.0]
  def change
    add_column :users, :smoke_test, :boolean, default: false, null: false
    add_index :users, :smoke_test
  end
end
