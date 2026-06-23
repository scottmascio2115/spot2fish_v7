# frozen_string_literal: true

class AddLinkFieldsToPosts < ActiveRecord::Migration[8.0]
  def change
    add_column :posts, :link_url, :string
    add_column :posts, :link_provider, :string
    add_column :posts, :link_title, :string
    add_column :posts, :link_description, :text
    add_column :posts, :link_image_url, :string
  end
end
