# frozen_string_literal: true

# Species reference table for the catch log. The table already exists in
# schema.rb (it was scaffolded ahead of the feature), so the create is guarded
# to stay idempotent across databases built from schema.rb vs. from scratch.
class CreateFishes < ActiveRecord::Migration[8.0]
  def change
    return if table_exists?(:fishes)

    create_table :fishes do |t|
      t.string :name, null: false
      t.string :scientific_name
      t.string :water_type
      t.text :description
      t.string :image_url
      t.string :common_baits
      t.string :typical_size_range
      t.string :fishing_techniques

      t.timestamps
    end

    add_index :fishes, :name, unique: true
    add_index :fishes, :scientific_name, unique: true, where: 'scientific_name IS NOT NULL'
    add_index :fishes, :water_type
  end
end
