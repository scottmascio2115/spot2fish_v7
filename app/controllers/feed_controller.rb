# frozen_string_literal: true

# Home feed: a ranked merge of posts (from you and anglers you follow), spots
# shared directly with you, public spots from anglers you follow, and public
# catches from you and anglers you follow. Items are scored by recency +
# engagement with a random jitter (see FeedRanker) that reshuffles on every
# fresh load, so each refresh surfaces a new mix. The shuffle seed is carried
# through pagination (the :seed param) so paged requests within one load stay
# consistent and items never duplicate or drop across pages.
class FeedController < ApplicationController
  # Content-type filters offered by the segmented control. "all" is the default
  # blend; the others narrow the feed to a single kind ("catches" also covers
  # trophies, which are milestones on a catch).
  FEED_TYPES = %w[all posts spots catches].freeze

  def index
    @post = current_user.posts.build
    @feed_seed = feed_seed
    @feed_type = feed_type
    @items = Kaminari.paginate_array(feed_items).page(params[:page]).per(20)
  end

  private

  # URL for the next infinite-scroll page, carrying the shuffle seed and active
  # type filter so appended pages stay consistent. nil on the last page (sentinel
  # renders nothing).
  helper_method def feed_next_url
    feed_path(page: @items.next_page, seed: feed_seed, type: filter_param) if @items.next_page
  end

  # Segments for the content-type segmented control (see shared/_content_filter).
  helper_method def feed_filter_segments
    [
      %w[all All dynamic_feed],
      %w[posts Posts article],
      %w[spots Spots location_on],
      %w[catches Catches phishing]
    ].map do |value, label, icon|
      { label: label, icon: icon, active: feed_type == value,
        url: feed_path(type: (value unless value == 'all')) }
    end
  end

  # Active content-type filter from the :type param, defaulting to the full blend.
  # Only an allow-listed value is honored (anything else falls back to "all").
  def feed_type
    @feed_type ||= FEED_TYPES.include?(params[:type]) ? params[:type] : 'all'
  end

  # The type to thread through pagination URLs; nil for the default so the URL
  # stays clean (Rails drops nil query params).
  def filter_param
    feed_type unless feed_type == 'all'
  end

  # New random seed each time the feed is loaded from scratch (a browser refresh
  # / page 1), so the blended order reshuffles. Pagination links carry it back
  # via the :seed param (see the view), keeping a given load's order stable.
  def feed_seed
    @feed_seed ||= params[:seed].presence&.to_i || SecureRandom.random_number(2**31)
  end

  def feed_items
    posts    = collection_for('posts') { feed_posts }
    spots    = collection_for('spots') { feed_spots }
    catches  = collection_for('catches') { feed_catches }
    trophies = collection_for('catches') { feed_trophies }
    FeedRanker.new(posts + spots + catches + trophies, seed: feed_seed,
                                                       like_counts: like_counts(posts, spots, catches)).ranked
  end

  # Materializes a feed source only when its type is in the current filter view,
  # so a narrowed feed never runs the queries it won't render.
  def collection_for(type)
    show_type?(type) ? yield.to_a : []
  end

  # Whether the given content type belongs in the current filter view.
  def show_type?(type)
    feed_type == 'all' || feed_type == type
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
