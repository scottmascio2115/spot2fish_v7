# frozen_string_literal: true

# Home feed: a ranked merge of posts (from you and anglers you follow), spots
# shared directly with you, and public spots from anglers you follow. Items are
# scored by recency + engagement with a per-login random jitter (see FeedRanker)
# so the feed reorders each login while staying stable within a session.
class FeedController < ApplicationController
  def index
    @post = current_user.posts.build
    @items = Kaminari.paginate_array(feed_items).page(params[:page]).per(20)
  end

  private

  def feed_items
    posts = feed_posts.to_a
    spots = feed_spots.to_a
    FeedRanker.new(posts + spots, seed: feed_seed, like_counts: like_counts(posts, spots)).ranked
  end

  # Stable within a session, rotates each login. Falls back to a constant when
  # current_sign_in_at is blank (keeps order deterministic for that edge case).
  def feed_seed
    current_user.current_sign_in_at.to_i ^ current_user.id
  end

  def like_counts(posts, spots)
    grouped_likes('Post', posts.map(&:id)).merge(grouped_likes('Spot', spots.map(&:id)))
  end

  def grouped_likes(type, ids)
    return {} if ids.empty?

    Like.where(likeable_type: type, likeable_id: ids)
        .group(:likeable_id).count
        .transform_keys { |id| [type, id] }
  end

  def feed_posts
    author_ids = current_user.following.ids << current_user.id
    Post.where(user_id: author_ids).not_under_review.includes(:user).with_attached_photo
  end

  def feed_spots
    Spot.where(id: feed_spot_ids).not_under_review.includes(:users)
  end

  def feed_spot_ids
    shared_ids = current_user.shared_spots.ids
    followed_public_ids = Spot.public_spots
                              .joins(:user_spots)
                              .where(user_spots: { user_id: current_user.following.ids })
                              .ids
    (shared_ids + followed_public_ids).uniq
  end
end
