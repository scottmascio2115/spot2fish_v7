# frozen_string_literal: true

# SEO-friendly slugs for the public fishing-spot pages (/fishing-spots/:slug).
# Only public spots get a slug (generated in Spot); the unique index guards
# against collisions. NULL for private/shared spots, so a plain unique index is fine.
class AddSlugToSpots < ActiveRecord::Migration[8.0]
  def change
    add_column :spots, :slug, :string
    add_index :spots, :slug, unique: true
  end
end
