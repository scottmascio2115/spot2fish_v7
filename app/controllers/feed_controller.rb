# frozen_string_literal: true

# Home feed. The default "All" view is a composed blend: each page of 20 aims
# for 10 videos (public video posts platform-wide), 5 authored items (posts,
# catches and trophies from you and anglers you follow) and 5 spots (shared
# directly with you or public from anglers you follow). FeedComposer assembles
# it with seeded weighted sampling so every fresh load rotates in a different
# mix, while one load's pages stay consistent: the shuffle :seed and the
# pool-freezing :at anchor are carried through pagination so paged requests
# never duplicate or drop items. Filtered views (?type=) narrow to a single
# kind and rank with FeedRanker instead. Queries live in FeedSources.
class FeedController < ApplicationController
  include WelcomeBackCard

  # Content-type filters offered by the segmented control. "all" is the default
  # blend; the others narrow the feed to a single kind ("catches" also covers
  # trophies, which are milestones on a catch; "videos" is platform-wide, not
  # follow-scoped, matching the blend's video pool; "public_spots" is a search
  # surface over all public spots, optionally near a location).
  FEED_TYPES = %w[all posts my_spots public_spots catches videos].freeze

  # Old bookmarks/links: the single "spots" tab became my_spots + public_spots.
  LEGACY_TYPES = { 'spots' => 'my_spots' }.freeze

  PER_PAGE = 20

  # [type param, segment label, icon] for the content-type segmented control.
  FILTER_SEGMENTS = [['all', 'All', 'dynamic_feed'], ['posts', 'Posts', 'article'],
                     ['my_spots', 'My Spots', 'location_on'], ['public_spots', 'Public Spots', 'travel_explore'],
                     ['catches', 'Catches', 'phishing'], ['videos', 'Videos', 'play_circle']].freeze

  before_action :page_unless_paging, only: :index

  def index
    @post = current_user.posts.build
    @feed_seed = feed_seed
    @items = case feed_type
             when 'all' then composed_items
             when 'public_spots' then public_spot_items
             else filtered_items
             end
    @comment_preload = CommentPreload.new(@items, viewer: current_user)
    # S2F-152: after composition, from the items already chosen (never changes them).
    @personal_bests = PersonalBests.for_viewer(current_user, @items.grep(Catch))
    @welcome_back = welcome_back_card
  end

  private

  # URL for the next infinite-scroll page, carrying the shuffle seed, the pool
  # anchor (blend only) and active type filter so appended pages stay
  # consistent. nil on the last page (sentinel renders nothing).
  helper_method def feed_next_url
    return unless @items.next_page

    feed_path(page: @items.next_page, seed: feed_seed, at: anchor_param, type: filter_param,
              **public_spot_search_params)
  end

  # Segments for the content-type segmented control (see shared/_content_filter).
  helper_method def feed_filter_segments
    FILTER_SEGMENTS.map do |value, label, icon|
      { label: label, icon: icon, active: feed_type == value,
        url: feed_path(type: (value unless value == 'all')) }
    end
  end

  # Active content-type filter from the :type param, defaulting to the full blend.
  # Only an allow-listed value is honored (anything else falls back to "all").
  helper_method def feed_type
    @feed_type ||= begin
      requested = LEGACY_TYPES.fetch(params[:type], params[:type])
      FEED_TYPES.include?(requested) ? requested : 'all'
    end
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

  def sources
    @sources ||= FeedSources.new(current_user, anchor_time: anchor_time)
  end

  # --- Composed "All" blend -------------------------------------------------

  # The composed sequence is a pure function of (seed, anchor, candidate
  # pools), so any page is just a slice of it — no server-side state needed to
  # know what earlier pages served. Only the current page's 20 refs are
  # hydrated into records.
  def composed_items
    refs = FeedComposer.new(sources.candidate_pools, seed: feed_seed, anchor: feed_anchor).refs
    offset = (current_page - 1) * PER_PAGE
    records = sources.hydrate(refs[offset, PER_PAGE] || [])
    Kaminari.paginate_array(records, limit: PER_PAGE, offset: offset, total_count: refs.size)
  end

  def current_page
    [params[:page].to_i, 1].max
  end

  # Epoch seconds freezing pool membership across all pages of one load, and
  # doubling as "now" for the composer's recency weights. Without it, content
  # created mid-scroll would shift the candidate windows (dupes/drops), and
  # wall-clock recency on later pages would drift the deterministic ordering.
  # Threaded through pagination as :at (:anchor is Rails' reserved option for
  # URL fragments, so it can't be a query param via feed_path).
  def feed_anchor
    @feed_anchor ||= params[:at].presence&.to_i || Time.current.to_i
  end

  def anchor_param = (feed_anchor if feed_type == 'all')

  # Anchor has whole-second precision, so the window's exclusive upper bound is
  # the start of the *next* second — content created within the anchor second
  # (sub-second timestamps) still belongs to the load.
  def anchor_time
    Time.zone.at(feed_anchor + 1)
  end

  # --- Filtered single-type views --------------------------------------------

  def filtered_items
    Kaminari.paginate_array(feed_items).page(params[:page]).per(PER_PAGE)
  end

  def feed_items
    items = filtered_collection
    FeedRanker.new(items, seed: feed_seed, like_counts: like_counts(items)).ranked
  end

  # Source methods feeding each filter tab: the Posts tab blends recasts in (a
  # recast is a reposted post), the Catches tab blends trophies in.
  FILTER_SOURCES = { 'posts' => %i[posts recasts], 'videos' => %i[videos],
                     'my_spots' => %i[my_spots], 'catches' => %i[catches trophies] }.freeze
  private_constant :FILTER_SOURCES

  def filtered_collection
    FILTER_SOURCES.fetch(feed_type, []).flat_map { |source| sources.public_send(source).to_a }
  end

  # --- Public-spots search view ----------------------------------------------

  # DB-paginated (never paginate_array): with coordinates the earthdistance
  # ORDER BY must win over FeedRanker, and the browse-all fallback shouldn't
  # load every public spot into memory.
  def public_spot_items
    public_spot_search.results.page(params[:page]).per(PER_PAGE)
  end

  helper_method def public_spot_search
    @public_spot_search ||= PublicSpotSearch.new(current_user, params)
  end

  # Threads the search context through infinite-scroll page URLs; nil values
  # are dropped by the router so non-search URLs stay clean.
  def public_spot_search_params
    return {} unless feed_type == 'public_spots'

    { q: params[:q].presence, lat: params[:lat].presence, lng: params[:lng].presence }.compact
  end

  # Batched like counts for FeedRanker's engagement signal (trophies aren't
  # likeable, so they simply never match a key).
  def like_counts(items)
    items.group_by { |item| item.class.name }
         .slice('Post', 'Spot', 'Catch')
         .each_with_object({}) do |(type, records), counts|
      counts.merge!(grouped_likes(type, records.map(&:id)))
    end
  end

  def grouped_likes(type, ids)
    return {} if ids.empty?

    Like.where(likeable_type: type, likeable_id: ids)
        .group(:likeable_id).count
        .transform_keys { |id| [type, id] }
  end
end
