# frozen_string_literal: true

# Discover feed: a public surface for anglers you don't follow yet. Shows posts
# from the curated official accounts merged with public spots from anyone, so a
# brand-new user always has something to browse. When the browser supplies
# lat/lng (geolocation), switches to distance-sorted public spots nearby.
class DiscoverController < ApplicationController
  include RankingSeed

  RADIUS_METERS = 80_467 # ~50 miles
  SUGGESTED_LIMIT = 5
  # Mixed into the ranking seed so Discover's jitter dimension differs from the
  # Anglers directory's for the same viewer/login (distinct results).
  DISCOVERY_SALT = 0x5D15C0

  before_action :page_unless_paging, only: :index

  def index
    @reference = reference_coords
    @suggested = suggested_anglers
    @angler_stats = AnglerStats.for(@suggested)
    @items = Kaminari.paginate_array(discover_items).page(params[:page]).per(20)
    @comment_preload = CommentPreload.new(@items, viewer: current_user)
  end

  # URL for the next infinite-scroll page, preserving the near-me coordinates so
  # paging stays in the same mode. nil on the last page.
  helper_method def discover_next_url
    return unless @items.next_page

    discover_path(page: @items.next_page, lat: params[:lat].presence, lng: params[:lng].presence)
  end

  private

  def discover_items
    return nearby_spots.to_a if @reference

    (official_posts.to_a + public_spots.to_a).sort_by(&:created_at).reverse
  end

  def official_posts
    Post.where(user_id: User.official.select(:id)).not_under_review
        .where.not(user_id: blocked_ids)
        .includes(:likes, :recasts, user: { avatar_attachment: :blob }).with_attached_photo
  end

  def public_spots
    without_blocked_owners(Spot.public_spots.not_smoke_owned.not_under_review)
      .includes(:likes, :spot_shares, users: { avatar_attachment: :blob }).ordered
  end

  def nearby_spots
    without_blocked_owners(Spot.public_spots.not_smoke_owned.not_under_review)
      .where.not(id: current_user.spots.select(:id))
      .near(@reference[:lat], @reference[:lng], RADIUS_METERS)
  end

  # Discover is a platform-wide surface, so blocked anglers' content has to be
  # excluded here (the follow-gated feed drops it when the block severs the follow).
  def blocked_ids
    current_user.blocked_user_ids
  end

  # Either direction, like the spot's own page (SpotsController#show): a card
  # must not lead to a page that answers "not found".
  def without_blocked_owners(scope)
    scope.where.not(id: UserSpot.spot_ids_of(current_user.blocked_either_way_ids))
  end

  # Tailored "fresh faces": rank anglers you don't follow yet by the discovery
  # profile (relevance + activity, heavy rotation). Backfills with official
  # accounts if you already follow nearly everyone, so the rail is never empty.
  def suggested_anglers
    # Only fall back to official accounts when there are no fresh faces at all, so
    # an angler who already follows everyone still sees a populated rail.
    fresh = fresh_anglers
    fresh = User.official.where.not(id: current_user.id).to_a if fresh.empty?
    fresh.first(SUGGESTED_LIMIT)
  end

  # Anglers the viewer doesn't follow yet, ranked by the discovery profile.
  def fresh_anglers
    pool = User.real.where.not(id: excluded_suggestion_ids).with_attached_avatar.to_a
    AnglerRanker.rank(pool, viewer: current_user, seed: ranking_seed ^ DISCOVERY_SALT,
                            profile: :discovery)
  end

  # Already-followed anglers, either side of a block, and the viewer themselves.
  def excluded_suggestion_ids
    current_user.following.ids + current_user.blocked_either_way_ids + [current_user.id]
  end

  def reference_coords
    lat = params[:lat].presence
    lng = params[:lng].presence
    return unless lat && lng

    { lat: Float(lat), lng: Float(lng) }
  rescue ArgumentError
    nil
  end
end
