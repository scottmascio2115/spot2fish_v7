# frozen_string_literal: true

# The home feed's content queries for one viewer: candidate pools (lightweight
# [type, id, created_at] tuples) for the composed blend, full scopes for the
# filtered single-type views, and ref hydration for the page being rendered —
# all with the same eager loading so cards render without N+1s.
#
# `anchor_time` freezes pool membership for the load (see FeedController's
# :at param); pool queries are bounded to the newest WINDOW candidates.
#
# Every pool and scope leaves out hidden authors: anglers on either side of a
# block with the viewer, and smoke-test accounts other than the viewer. These
# are read-side filters: a follow or spot share that outlives a block is left
# in place and simply filtered here.
class FeedSources
  WINDOW = 300

  def initialize(viewer, anchor_time:, window: WINDOW)
    @viewer = viewer
    @anchor_time = anchor_time
    @window = window
  end

  # --- Candidate pools for FeedComposer --------------------------------------

  def candidate_pools
    { videos: pool('Post', video_scope),
      authored: authored_pool,
      spots: pool('Spot', without_hidden_owners(Spot.where(id: feed_spot_ids)).not_under_review) }
  end

  # --- Full scopes for the filtered views ------------------------------------

  def posts
    post_includes(without_hidden_authors(Post.where(user_id: followed_author_ids)))
  end

  # Recasts by anglers you follow, for the "Posts" filter tab (a recast is a
  # reposted post). recast_includes applies the :visible scope + eager loads.
  def recasts
    recast_includes(crew_recasts(followed_author_ids))
  end

  # Platform-wide video posts (the Videos filter and the blend's video pool
  # share this scoping): any angler's video, minus smoke-test accounts.
  def videos
    post_includes(video_scope.order(created_at: :desc).limit(@window))
  end

  # The feed's "My Spots" tab: the viewer's own spots (always kept) plus ones
  # shared directly with them by an owner who is not a hidden author. (The
  # "All" blend's spot pool stays shared + followed public — see
  # feed_spot_ids.)
  def my_spots
    shared_with_me = without_hidden_owners(Spot.where(id: @viewer.shared_spots.select(:id)))
    spot_includes(Spot.where(id: @viewer.spots.select(:id)).or(shared_with_me))
  end

  def catches
    catch_includes(without_hidden_authors(Catch.where(user_id: followed_author_ids)).shared_publicly)
  end

  # Trophies won by you or anglers you follow. Eager-load species, the winning
  # catch + its photo and the angler so the trophy card (and its private-spot
  # redaction) renders without N+1s.
  def trophies
    trophy_includes(crew_trophies(followed_author_ids))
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
    when 'Recast' then recast_includes(Recast.where(id: ids))
    when 'Spot' then spot_includes(Spot.where(id: ids))
    end
  end

  # --- Pools ------------------------------------------------------------------

  # Newest-WINDOW [type, id, created_at] tuples from a candidate scope. `cols`
  # names the id/created_at columns to pluck (qualified for joined scopes).
  def pool(type, scope, cols = %i[id created_at])
    windowed(scope).pluck(*cols).map { |id, created_at| [type, id, created_at] }
  end

  # Non-video posts, catches, trophies and recasts from your crew, merged
  # newest-first and capped at one window. Videos are excluded here by
  # construction (they live only in the video pool), so the pools never
  # duplicate. Recasts key on their own created_at, resurfacing older posts.
  def authored_pool
    crew_scopes.flat_map { |type, scope, cols| pool(type, scope, cols) }
               .sort_by { |_, _, created_at| created_at }.reverse.first(@window)
  end

  # [type, scope, id/created_at columns] for each crew content type. Trophy and
  # Recast join another table, so their columns are qualified to disambiguate.
  def crew_scopes
    ids = followed_author_ids
    [['Post',   without_hidden_authors(Post.non_videos.where(user_id: ids)).not_under_review, %i[id created_at]],
     ['Catch',  without_hidden_authors(Catch.where(user_id: ids)).shared_publicly.not_under_review,
      %i[id created_at]],
     ['Trophy', crew_trophies(ids).visible, %w[trophies.id trophies.created_at]],
     ['Recast', crew_recasts(ids).visible, %w[recasts.id recasts.created_at]]]
  end

  # Trophies won by these anglers, minus hidden authors (filtered on the
  # winning catch's angler through the join).
  def crew_trophies(ids)
    without_hidden_authors(Trophy.joins(:catch).where(catches: { user_id: ids }), :catches)
  end

  # Recasts by these anglers, minus hidden recasters and recasts of a post by a
  # hidden author (the join is the one Recast.visible makes).
  def crew_recasts(ids)
    recasts = without_hidden_authors(Recast.joins(:post).where(user_id: ids))
    without_hidden_authors(recasts, :posts)
  end

  # Freezes a pool query to the load's anchor and bounds it to the newest
  # WINDOW candidates (id tiebreaker keeps the window itself stable).
  def windowed(scope)
    scope.where(created_at: ...@anchor_time).order(created_at: :desc, id: :desc).limit(@window)
  end

  # --- Scoping + eager loading -------------------------------------------------

  # The video pool is platform-wide (not follow-gated), so hidden authors must
  # be excluded here explicitly.
  def video_scope
    without_hidden_authors(Post.videos.not_under_review)
  end

  # --- Hidden authors ------------------------------------------------------------

  # Leaves out rows whose `table.user_id` is a hidden author: anyone on either
  # side of a block with the viewer (memoized on the viewer; `where.not(x: [])`
  # is a no-op) or a smoke-test account other than the viewer (a subquery, so
  # it never grows with throwaway sign-ups). The viewer's own id is in neither.
  def without_hidden_authors(scope, table = nil)
    scope.where.not(user_id_column(table, @viewer.blocked_either_way_ids))
         .where.not(user_id_column(table, smoke_author_ids))
  end

  def user_id_column(table, ids)
    table ? { table => { user_id: ids } } : { user_id: ids }
  end

  # Leaves out spots owned by a hidden author (the pattern Discover uses).
  def without_hidden_owners(scope)
    scope.where.not(id: UserSpot.spot_ids_of(@viewer.blocked_either_way_ids))
         .where.not(id: UserSpot.spot_ids_of(smoke_author_ids))
  end

  def smoke_author_ids
    User.smoke_accounts.where.not(id: @viewer.id).select(:id)
  end

  def post_includes(scope)
    scope.not_under_review.includes(:likes, :recasts, user: { avatar_attachment: :blob }).with_attached_photo
  end

  def spot_includes(scope)
    scope.not_under_review.includes(:likes, :spot_shares, users: { avatar_attachment: :blob })
  end

  def catch_includes(scope)
    scope.not_under_review
         .includes(:likes, :fish, :spot, user: { avatar_attachment: :blob }).with_attached_photo
  end

  # `visible` (not just not_under_review): a trophy never rides into a feed on
  # a private catch, including one made private mid-scroll.
  def trophy_includes(scope)
    scope.visible
         .includes(:fish, :likes, catch: [:spot, { photo_attachment: :blob, user: { avatar_attachment: :blob } }])
  end

  # A recast renders the underlying post card (with a "recast this" lead-in), so
  # eager-load the recaster plus everything post_includes would load on the post.
  def recast_includes(scope)
    scope.visible.includes(user: { avatar_attachment: :blob },
                           post: [:likes, :recasts, { user: { avatar_attachment: :blob }, photo_attachment: :blob }])
  end

  def following_ids
    @following_ids ||= @viewer.following.ids
  end

  def followed_author_ids
    @followed_author_ids ||= following_ids + [@viewer.id]
  end

  # Shared-with-me plus followed anglers' public spots. Hidden owners are left
  # out by candidate_pools (without_hidden_owners), which also catches a share
  # or follow row that outlived a block.
  def feed_spot_ids
    followed_public_ids = Spot.public_spots.joins(:user_spots)
                              .where(user_spots: { user_id: following_ids }).ids
    (@viewer.shared_spots.ids + followed_public_ids).uniq
  end
end
