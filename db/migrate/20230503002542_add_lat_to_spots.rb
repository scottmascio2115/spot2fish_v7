class AddLatToSpots < ActiveRecord::Migration[7.0]
  def change
    add_column :spots, :lat, :decimal,  precision: 10, scale: 6
    add_column :spots, :lng, :decimal,  precision: 10, scale: 6

    add_index :spots, :lat
    add_index :spots, :lng
    add_index :spots, "ll_to_earth(lat, lng)", using: :gist
  end
end
