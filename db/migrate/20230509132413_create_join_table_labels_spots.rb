class CreateJoinTableLabelsSpots < ActiveRecord::Migration[7.0]
  def change
    create_join_table :spots, :labels do |t|
      t.index [:spot_id, :label_id]
      t.index [:label_id, :spot_id]
    end
  end
end
