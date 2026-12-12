# frozen_string_literal: true

# Batches the comment queries for a page of feed cards. Each card's comment
# section needs its visible-comment count and its top comments (most-liked
# first, PER_PAGE of them) — queried per card, that's 2 queries × 20 cards.
# This preloads both across the whole page in a handful of grouped queries:
# one count query per commentable type, one window-function ranking query per
# type, and one hydration query for the winning comments.
#
# Controllers set @comment_preload for card-listing pages; comments/_section
# consults it via CommentsHelper#comment_preload and falls back to per-card
# queries when absent (single-record pages, turbo-stream re-renders).
class CommentPreload
  def initialize(commentables, viewer: nil, per_page: CommentsController::PER_PAGE)
    @viewer = viewer
    @per_page = per_page
    # A recast renders its underlying post's card, so preload against the post.
    @records = commentables.map { |item| item.is_a?(Recast) ? item.post : item }
                           .select { |item| item.respond_to?(:comments) }
                           .index_by { |item| key(item) }
    @ids_by_type = @records.keys.group_by(&:first).transform_values { |keys| keys.map(&:last) }
  end

  # The card's first page of comments, shaped like the per-card query result:
  # a paginatable list whose next_page drives the "Load more comments" link.
  def comments_for(commentable)
    Kaminari.paginate_array(top_comments.fetch(key(commentable), []),
                            limit: @per_page, offset: 0,
                            total_count: count_for(commentable))
  end

  def count_for(commentable)
    counts.fetch(key(commentable), 0)
  end

  private

  def key(commentable)
    [commentable.class.name, commentable.id]
  end

  def counts
    @counts ||= @ids_by_type.each_with_object({}) do |(type, ids), acc|
      Comment.not_under_review.visible_to(@viewer)
             .where(commentable_type: type, commentable_id: ids)
             .group(:commentable_id).count
             .each { |id, count| acc[[type, id]] = count }
    end
  end

  # { [type, id] => [comments] } with likes/author preloaded, ordered like
  # Comment.most_liked (likes desc, newest first).
  def top_comments
    @top_comments ||= winners.group_by { |comment| [comment.commentable_type, comment.commentable_id] }
                             .transform_values do |comments|
      comments.sort_by { |comment| [-comment.likes.size, -comment.created_at.to_f] }
    end
  end

  def winners
    Comment.where(id: winner_ids)
           .includes(:likes, user: { avatar_attachment: :blob })
           .each { |comment| attach_commentable(comment) } # rubocop:disable Rails/FindEach -- a handful of ids; the relation is the return value
  end

  # Hand each comment the page's own card record as its commentable instead of
  # loading a second copy. The page's records carry their eager loads (a
  # post's author, a spot's owners), so the per-comment "may I delete this?"
  # check (CommentsHelper#can_delete_comment?) reads them without a query per
  # comment.
  def attach_commentable(comment)
    record = @records[[comment.commentable_type, comment.commentable_id]]
    comment.association(:commentable).target = record if record
  end

  # Top per_page comment ids per commentable, ranked in the database with a
  # window function so a card with a huge thread never loads it all.
  def winner_ids
    @ids_by_type.flat_map do |type, ids|
      Comment.from(ranked_comments(type, ids), :comments)
             .where(comments: { rn: ..@per_page }).pluck(:id)
    end
  end

  def ranked_comments(type, ids)
    Comment.not_under_review.visible_to(@viewer)
           .where(commentable_type: type, commentable_id: ids)
           .left_joins(:likes)
           .group(:id)
           .select(:id, Arel.sql(<<~SQL.squish))
             ROW_NUMBER() OVER (
               PARTITION BY comments.commentable_id
               ORDER BY COUNT(likes.id) DESC, comments.created_at DESC
             ) AS rn
           SQL
  end
end
