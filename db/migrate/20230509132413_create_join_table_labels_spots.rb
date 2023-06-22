class CreateJoinTableLabelsSpots < ActiveRecord::Migration[7.0]
  def change
    create_table :label_spots do |t|
      t.belongs_to :label, null: false
      t.belongs_to :spot, null: false

      t.timestamps null: false
    end

    add_foreign_key :label_spots, :spots
    add_foreign_key :label_spots, :labels
  end
end
