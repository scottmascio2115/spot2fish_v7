class AddLatToSpots < ActiveRecord::Migration[7.0]
  def change
    if Rails.env.production?
      add_index :spots, "ll_to_earth(lat, long)", using: :gist
    else
      add_column :spots, :lat, :decimal, null: false
      add_column :spots, :long, :decimal, null: false

      add_index :spots, :lat
      add_index :spots, :long
      add_index :spots, "ll_to_earth(lat, long)", using: :gist
    end
  end
end
