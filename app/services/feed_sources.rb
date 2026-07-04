# frozen_string_literal: true

# The home feed's content queries for one viewer: candidate pools (lightweight
# [type, id, created_at] tuples) for the composed blend, full scopes for the
# filtered single-type views, and ref hydration for the page being rendered —
# all with the same eager loading so cards render without N+1s.
#
# `anchor_time` freezes pool membership for the load (see FeedController's
# :at param); pool queries are bounded to the newest WINDOW candidates.
class FeedSources
  WINDOW = 300

  def initialize(viewer, anchor_time:, window: WINDOW)
    @viewer = viewer
    @anchor_time = anchor_time
    @window = window
  end

  # --- Candidate pools for FeedComposer --------------------------------------

  def candidate_pools
    { videos: video_pool, authored: authored_pool, spots: spot_pool }
  end

  # --- Full scopes for the filtered views ------------------------------------

  def posts
    post_includes(Post.where(user_id: followed_author_ids))
  end

  # Platform-wide video posts (the Videos filter and the blend's video pool
  # share this scoping): any angler's video, minus smoke-test accounts.
  def videos
    post_includes(video_scope.order(created_at: :desc).limit(@window))
  end

  # The feed's "My Spots" tab: the viewer's own spots plus ones shared
  # directly with them. (The "All" blend's spot pool stays shared + followed
  # public — see feed_spot_ids.)
  def my_spots
    spot_includes(Spot.where(id: @viewer.spots.select(:id))
                      .or(Spot.where(id: @viewer.shared_spots.select(:id))))
  end

  def catches
    catch_includes(Catch.where(user_id: followed_author_ids).shared_publicly)
  end

  # Trophies won by you or anglers you follow. Eager-load species, the winning
  # catch + its photo and the angler so the trophy card (and its private-spot
  # redaction) renders without N+1s.
  def trophies
    trophy_includes(Trophy.joins(:catch).where(catches: { user_id: followed_author_ids }))
  end

  # --- Hydration --------------------------------------------------------------

  # Fetches a page of refs grouped by type (one query each) and maps them back
  # into ref order. not_under_review is re-applied by the includes helpers, so
  # an item reported mid-scroll silently drops (a short page, never a duplicate).
  def hydrate(refs)
    index = {}
    refs.group_by(&:first).each do |type, pairs|
      records_for(type, pairs.map(&:last)).each { |record| index[[type, record.id]] = record }
    end
    refs.filter_map { |ref| index[ref] }
  end

  private

  def records_for(type, ids)
    case type
    when 'Post' then post_includes(Post.where(id: ids))
    when 'Catch' then catch_includes(Catch.where(id: ids))
    when 'Trophy' then trophy_includes(Trophy.where(id: ids))
    when 'Spot' then spot_includes(Spot.where(id: ids))
    end
  end

  # --- Pools ------------------------------------------------------------------

  def video_pool
    tuples('Post', windowed(video_scope).pluck(:id, :created_at))
  end

  # Non-video posts, catches and trophies from your crew, merged newest-first
  # and capped at one window. Videos are excluded here by construction (they
  # live only in the video pool), so the two pools can never duplicate.
  def authored_pool
    (authored_post_tuples + catch_tuples + trophy_tuples)
      .sort_by { |_, _, created_at| created_at }.reverse.first(@window)
  end

  def authored_post_tuples
    scope = Post.non_videos.where(user_id: followed_author_ids).not_under_review
    tuples('Post', windowed(scope).pluck(:id, :created_at))
  end

  def catch_tuples
    scope = Catch.where(user_id: followed_author_ids).shared_publicly.not_under_review
    tuples('Catch', windowed(scope).pluck(:id, :created_at))
  end

  def trophy_tuples
    scope = Trophy.joins(:catch).where(catches: { user_id: followed_author_ids }).not_under_review
    tuples('Trophy', windowed(scope).pluck('trophies.id', 'trophies.created_at'))
  end

  def spot_pool
    tuples('Spot', windowed(Spot.where(id: feed_spot_ids).not_under_review).pluck(:id, :created_at))
  end

  # Freezes a pool query to the load's anchor and bounds it to the newest
  # WINDOW candidates (id tiebreaker keeps the window itself stable).
  def windowed(scope)
    scope.where(created_at: ...@anchor_time).order(created_at: :desc, id: :desc).limit(@window)
  end

  def tuples(type, rows)
    rows.map { |id, created_at| [type, id, created_at] }
  end

  # --- Scoping + eager loading -------------------------------------------------

  # The video pool is platform-wide (not follow-gated), so blocked authors must
  # be excluded here explicitly (`where.not(user_id: [])` is a no-op).
  def video_scope
    Post.videos.not_under_review
        .where.not(user_id: User.smoke_accounts.select(:id)).where.not(user_id: @viewer.blocked_user_ids)
  end

  def post_includes(scope)
    scope.not_under_review.includes(:likes, user: { avatar_attachment: :blob }).with_attached_photo
  end

  def spot_includes(scope)
    scope.not_under_review.includes(:likes, :spot_shares, users: { avatar_attachment: :blob })
  end

  def catch_includes(scope)
    scope.not_under_review
         .includes(:likes, :fish, :spot, user: { avatar_attachment: :blob }).with_attached_photo
  end

  def trophy_includes(scope)
    scope.not_under_review
         .includes(:fish, catch: [:spot, { photo_attachment: :blob, user: { avatar_attachment: :blob } }])
  end

  def following_ids
    @following_ids ||= @viewer.following.ids
  end

  def followed_author_ids
    @followed_author_ids ||= following_ids + [@viewer.id]
  end

  def feed_spot_ids
    followed_public_ids = Spot.public_spots.joins(:user_spots)
                              .where(user_spots: { user_id: following_ids }).ids
    # Blocking severs the follow, but a spot the blocked angler shared with
    # the viewer earlier would otherwise still surface via shared_spots.
    (@viewer.shared_spots.ids + followed_public_ids).uniq -
      Spot.joins(:user_spots).where(user_spots: { user_id: @viewer.blocked_user_ids }).ids
  end
end
