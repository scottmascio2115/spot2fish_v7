# frozen_string_literal: true

class UserSpots < ActiveRecord::Migration[7.0]
  def change
    create_table :user_spots do |t|
      t.integer :spot_id
      t.integer :user_id

      t.timestamps null: false
    end
  end
end
