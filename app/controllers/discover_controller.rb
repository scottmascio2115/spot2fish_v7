# frozen_string_literal: true

# Discover feed: a public surface for anglers you don't follow yet. Shows posts
# from the curated official accounts merged with public spots from anyone, so a
# brand-new user always has something to browse. When the browser supplies
# lat/lng (geolocation), switches to distance-sorted public spots nearby.
class DiscoverController < ApplicationController
  RADIUS_METERS = 80_467 # ~50 miles
  SUGGESTED_LIMIT = 5

  def index
    @reference = reference_coords
    @suggested = suggested_anglers
    @items = Kaminari.paginate_array(discover_items).page(params[:page]).per(20)
  end

  private

  def discover_items
    return nearby_spots.to_a if @reference

    (official_posts.to_a + public_spots.to_a).sort_by(&:created_at).reverse
  end

  def official_posts
    Post.where(user_id: User.official.select(:id)).not_under_review.includes(:user).with_attached_photo
  end

  def public_spots
    Spot.public_spots.not_under_review.includes(:users).ordered
  end

  def nearby_spots
    Spot.public_spots
        .not_under_review
        .where.not(id: current_user.spots.select(:id))
        .near(@reference[:lat], @reference[:lng], RADIUS_METERS)
  end

  def suggested_anglers
    User.official.where.not(id: current_user.id).limit(SUGGESTED_LIMIT)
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
