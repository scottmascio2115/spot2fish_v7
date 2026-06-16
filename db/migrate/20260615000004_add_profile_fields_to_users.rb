# frozen_string_literal: true

class AddProfileFieldsToUsers < ActiveRecord::Migration[8.0]
  def change
    add_column :users, :display_name, :string
    add_column :users, :bio, :text
  end
end
