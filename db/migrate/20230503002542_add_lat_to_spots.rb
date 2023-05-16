class AddLatToSpots < ActiveRecord::Migration[7.0]
  def change
    add_column :spots, :lat, :decimal,  precision: 10, scale: 6
    add_column :spots, :long, :decimal,  precision: 10, scale: 6

    add_index :spots, :lat
    add_index :spots, :long
    add_index :spots, "ll_to_earth(lat, long)", using: :gist
  end
end
