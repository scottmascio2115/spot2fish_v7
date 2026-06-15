# frozen_string_literal: true

class CreateSpotShares < ActiveRecord::Migration[8.0]
  def change
    create_table :spot_shares do |t|
      t.references :spot, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true

      t.timestamps
    end

    add_index :spot_shares, %i[spot_id user_id], unique: true
  end
end
