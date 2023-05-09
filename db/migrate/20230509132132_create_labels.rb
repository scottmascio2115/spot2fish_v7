class CreateLabels < ActiveRecord::Migration[7.0]
  def change
    create_table :labels do |t|
      t.string :name, null: false
      t.string :description
      t.string :color

      t.timestamps
    end

    add_reference :labels, :user, null: false, foreign_key: true
  end
end
