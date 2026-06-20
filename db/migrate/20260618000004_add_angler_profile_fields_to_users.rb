# frozen_string_literal: true

class AddAnglerProfileFieldsToUsers < ActiveRecord::Migration[8.0]
  def change
    add_column :users, :experience_level, :string
    add_column :users, :favorite_species, :string
    add_column :users, :home_water, :string
    add_column :users, :fishing_styles, :string, array: true, default: [], null: false
  end
end
