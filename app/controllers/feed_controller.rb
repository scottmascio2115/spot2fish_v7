# frozen_string_literal: true

# Home feed: a chronological merge of posts (from you and anglers you follow),
# spots shared directly with you, and public spots from anglers you follow.
class FeedController < ApplicationController
  def index
    @post = current_user.posts.build
    @items = Kaminari.paginate_array(feed_items).page(params[:page]).per(20)
  end

  private

  def feed_items
    (feed_posts.to_a + feed_spots.to_a).sort_by(&:created_at).reverse
  end

  def feed_posts
    author_ids = current_user.following.ids << current_user.id
    Post.where(user_id: author_ids).includes(:user).with_attached_photo
  end

  def feed_spots
    Spot.where(id: feed_spot_ids).includes(:users)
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
