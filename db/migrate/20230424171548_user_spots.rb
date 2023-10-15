# frozen_string_literal: true

class UserSpots < ActiveRecord::Migration[7.0]
  def change
    if Rails.env.production?
    else
      create_table :user_spots do |t|
        t.belongs_to :spot, null: false
        t.belongs_to :user, null: false

        t.timestamps null: false
      end

      add_foreign_key :user_spots, :spots
      add_foreign_key :user_spots, :users
    end
  end
end
