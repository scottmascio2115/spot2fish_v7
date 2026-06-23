# frozen_string_literal: true

class AddBirthdateToUsers < ActiveRecord::Migration[8.0]
  def change
    add_column :users, :birthdate, :date
  end
end
