# frozen_string_literal: true

class DropLabelsAndSpotColor < ActiveRecord::Migration[8.0]
  def up
    drop_table :label_spots
    drop_table :labels
    remove_column :spots, :color
  end

  def down
    add_column :spots, :color, :string

    create_table :labels do |t|
      t.string :name, null: false
      t.string :description
      t.string :color
      t.timestamps
      t.bigint :user_id, null: false
      t.index :user_id, name: 'index_labels_on_user_id'
    end

    create_table :label_spots do |t|
      t.bigint :label_id, null: false
      t.bigint :spot_id, null: false
      t.timestamps
      t.index :label_id, name: 'index_label_spots_on_label_id'
      t.index :spot_id, name: 'index_label_spots_on_spot_id'
    end
  end
end
