# frozen_string_literal: true

# Comments were post-only; generalize to a polymorphic `commentable` so spots
# (and later catches) can reuse the same comment system. Backfills existing
# rows as Post comments before dropping the old `post_id` column.
class MakeCommentsPolymorphic < ActiveRecord::Migration[8.0]
  def up
    add_reference :comments, :commentable, polymorphic: true, null: true, index: true

    execute <<~SQL.squish
      UPDATE comments
      SET commentable_type = 'Post', commentable_id = post_id
      WHERE post_id IS NOT NULL
    SQL

    change_column_null :comments, :commentable_type, false
    change_column_null :comments, :commentable_id, false

    remove_reference :comments, :post, foreign_key: true, index: true
  end

  def down
    add_reference :comments, :post, foreign_key: true, index: true

    execute <<~SQL.squish
      UPDATE comments
      SET post_id = commentable_id
      WHERE commentable_type = 'Post'
    SQL

    # Rows attached to non-Post commentables can't be represented post-only.
    execute 'DELETE FROM comments WHERE post_id IS NULL'
    change_column_null :comments, :post_id, false

    remove_reference :comments, :commentable, polymorphic: true, index: true
  end
end
