# frozen_string_literal: true

class CreateSpots < ActiveRecord::Migration[7.0]
  def change
    if Rails.env.production?
    else
      create_table :spots do |t|
        t.string :name, null: false

        t.timestamps
      end
    end
  end
end
