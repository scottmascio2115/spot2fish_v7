class AddColorToSpots < ActiveRecord::Migration[7.0]
  def change
    add_column :spots, :color, :string
  end
end
