# frozen_string_literal: true

# The home feed's content queries for one viewer: candidate pools (lightweight
# [type, id, created_at] tuples) for the composed blend, full scopes for the
# filtered single-type views, and ref hydration for the page being rendered —
# all with the same eager loading so cards render without N+1s.
#
# `anchor_time` freezes pool membership for the load (see FeedController's
# :at param); pool queries are bounded to the newest WINDOW candidates.
#
# Every pool and scope leaves out HiddenAuthors (either side of a block with
# the viewer, smoke-test accounts other than the viewer).
class FeedSources
  WINDOW = 300
  # The ref types #hydrate accepts (FeedComposer's pools never hand out others).
  HYDRATED = [Post, Catch, Trophy, Recast, Spot].index_by(&:name).freeze

  def initialize(viewer, anchor_time:, window: WINDOW)
    @viewer = viewer
    @anchor_time = anchor_time
    @window = window
  end

  # --- Candidate pools for FeedComposer --------------------------------------

  def candidate_pools
    { videos: pool('Post', video_scope),
      authored: authored_pool,
      spots: pool('Spot', hidden.exclude_owners(Spot.where(id: feed_spot_ids)).not_under_review) }
  end

  # --- Full scopes for the filtered views ------------------------------------

  def posts
    post_includes(hidden.exclude(Post.where(user_id: followed_author_ids)))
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
    shared_with_me = hidden.exclude_owners(Spot.where(id: @viewer.shared_spots.select(:id)))
    spot_includes(Spot.where(id: @viewer.spots.select(:id)).or(shared_with_me))
  end

  def catches
    catch_includes(hidden.exclude(Catch.where(user_id: followed_author_ids)).shared_publicly)
  end

  # Trophies won by you or anglers you follow. Eager-load species, the winning
  # catch + its photo and the angler so the trophy card (and its private-spot
  # redaction) renders without N+1s.
  def trophies
    trophy_includes(crew_trophies(followed_author_ids))
  end

  # --- Hydration --------------------------------------------------------------

  # Fetches a page of refs grouped by type (one query each) and maps them back
  # into ref order. Hydration is never weaker than the pools it serves: it
  # re-applies not_under_review (the includes helpers), catch privacy (and
  # Trophy.visible), spot visibility for the viewer (public, owned or shared
  # with them) and HiddenAuthors (a block either way, smoke-test accounts), so
  # an item reported, made private or blocked mid-scroll silently drops. That
  # makes a short page, never a refill from later refs and never a duplicate.
  def hydrate(refs)
    index = {}
    refs.group_by(&:first).each do |type, pairs|
      records_for(type, pairs.map(&:last)).each { |record| index[[type, record.id]] = record }
    end
    refs.filter_map { |ref| index[ref] }
  end

  private

  # Added WHERE clauses on the one query per type, no per-record checks: the
  # hidden-author rule each pool applies (HiddenAuthors#exclude_from), catch
  # privacy, and spot visibility as an id subquery so visible_to's joins and
  # DISTINCT stay out of spot_includes' eager loading.
  def records_for(type, ids)
    scope = hidden.exclude_from(HYDRATED.fetch(type).where(id: ids))
    case type
    when 'Post' then post_includes(scope)
    when 'Catch' then catch_includes(scope.shared_publicly)
    when 'Trophy' then trophy_includes(scope)
    when 'Recast' then recast_includes(scope)
    when 'Spot' then spot_includes(scope.where(id: Spot.visible_to(@viewer).select(:id)))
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
    [['Post',   hidden.exclude(Post.non_videos.where(user_id: ids)).not_under_review, %i[id created_at]],
     ['Catch',  hidden.exclude(Catch.where(user_id: ids)).shared_publicly.not_under_review, %i[id created_at]],
     ['Trophy', crew_trophies(ids).visible, %w[trophies.id trophies.created_at]],
     ['Recast', crew_recasts(ids).visible, %w[recasts.id recasts.created_at]]]
  end

  # Trophies won by these anglers, minus hidden authors (by the catch's angler).
  def crew_trophies(ids) = hidden.exclude_from(Trophy.where(catches: { user_id: ids }))

  # Recasts by these anglers, minus hidden recasters and recasts of a post by a
  # hidden author.
  def crew_recasts(ids) = hidden.exclude_from(Recast.where(user_id: ids))

  # Freezes a pool query to the load's anchor and bounds it to the newest
  # WINDOW candidates (id tiebreaker keeps the window itself stable).
  def windowed(scope)
    scope.where(created_at: ...@anchor_time).order(created_at: :desc, id: :desc).limit(@window)
  end

  # --- Scoping + eager loading -------------------------------------------------

  # The video pool is platform-wide (not follow-gated), so hidden authors must
  # be excluded here explicitly.
  def video_scope = hidden.exclude(Post.videos.not_under_review)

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
         .includes(:fish, :likes,
                   catch: { spot: :reports, photo_attachment: :blob, user: { avatar_attachment: :blob } })
  end

  # A recast renders the underlying post card (with a "recast this" lead-in), so
  # eager-load the recaster plus everything post_includes would load on the post.
  def recast_includes(scope)
    scope.visible.includes(user: { avatar_attachment: :blob },
                           post: [:likes, :recasts, { user: { avatar_attachment: :blob }, photo_attachment: :blob }])
  end

  def hidden = (@hidden ||= HiddenAuthors.new(@viewer))

  def following_ids
    @following_ids ||= @viewer.following.ids
  end

  def followed_author_ids
    @followed_author_ids ||= following_ids + [@viewer.id]
  end

  # Shared-with-me plus followed anglers' public spots. Hidden owners are left
  # out by candidate_pools (HiddenAuthors#exclude_owners), which also catches a
  # share or follow row that outlived a block.
  def feed_spot_ids
    followed_public_ids = Spot.public_spots.joins(:user_spots)
                              .where(user_spots: { user_id: following_ids }).ids
    (@viewer.shared_spots.ids + followed_public_ids).uniq
  end
end
