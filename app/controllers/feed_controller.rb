# frozen_string_literal: true

# Home feed: a ranked merge of posts (from you and anglers you follow), spots
# shared directly with you, public spots from anglers you follow, and public
# catches from you and anglers you follow. Items are scored by recency +
# engagement with a per-login random jitter (see FeedRanker) so the feed
# reorders each login while staying stable within a session.
class FeedController < ApplicationController
  include RankingSeed

  def index
    @post = current_user.posts.build
    @items = Kaminari.paginate_array(feed_items).page(params[:page]).per(20)
  end

  private

  def feed_items
    posts    = feed_posts.to_a
    spots    = feed_spots.to_a
    catches  = feed_catches.to_a
    trophies = feed_trophies.to_a
    FeedRanker.new(posts + spots + catches + trophies, seed: ranking_seed,
                                                       like_counts: like_counts(posts, spots, catches)).ranked
  end

  def like_counts(posts, spots, catches)
    grouped_likes('Post', posts.map(&:id))
      .merge(grouped_likes('Spot', spots.map(&:id)))
      .merge(grouped_likes('Catch', catches.map(&:id)))
  end

  def grouped_likes(type, ids)
    return {} if ids.empty?

    Like.where(likeable_type: type, likeable_id: ids)
        .group(:likeable_id).count
        .transform_keys { |id| [type, id] }
  end

  def feed_posts
    author_ids = current_user.following.ids << current_user.id
    Post.where(user_id: author_ids).not_under_review
        .includes(:likes, user: { avatar_attachment: :blob }).with_attached_photo
  end

  def feed_spots
    Spot.where(id: feed_spot_ids).not_under_review
        .includes(:likes, users: { avatar_attachment: :blob })
  end

  def feed_catches
    author_ids = current_user.following.ids << current_user.id
    Catch.where(user_id: author_ids).shared_publicly.not_under_review
         .includes(:likes, :fish, :spot, user: { avatar_attachment: :blob }).with_attached_photo
  end

  # Trophies won by you or anglers you follow. Eager-load species, the winning
  # catch + its photo, the angler and the comment thread so the trophy card (and
  # its private-spot redaction) renders without N+1s.
  def feed_trophies
    author_ids = current_user.following.ids << current_user.id
    Trophy.not_under_review
          .joins(:catch).where(catches: { user_id: author_ids })
          .includes(:fish, comments: :user,
                           catch: [:spot, { photo_attachment: :blob, user: { avatar_attachment: :blob } }])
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
