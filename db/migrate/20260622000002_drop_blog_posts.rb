# frozen_string_literal: true

class DropBlogPosts < ActiveRecord::Migration[8.0]
  def change
    drop_table :blog_posts do |t|
      t.string :title, null: false
      t.text :content, null: false
      t.string :slug, null: false
      t.date :published_date, null: false

      t.timestamps

      t.index :slug, unique: true
      t.index :published_date
    end
  end
end
