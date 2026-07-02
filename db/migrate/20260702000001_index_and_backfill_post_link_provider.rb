# frozen_string_literal: true

# The feed's video pool queries posts by link_provider platform-wide, so the
# column needs an index. Rows created before link_provider shipped may have a
# link_url but a NULL provider — classify those so they join the pool.
class IndexAndBackfillPostLinkProvider < ActiveRecord::Migration[8.0]
  def up
    add_index :posts, :link_provider, if_not_exists: true

    Post.reset_column_information
    Post.where.not(link_url: [nil, '']).where(link_provider: nil).find_each do |post|
      post.update_column(:link_provider, EmbeddableLink.new(post.link_url).provider)
    end
  end

  def down
    remove_index :posts, :link_provider
  end
end
