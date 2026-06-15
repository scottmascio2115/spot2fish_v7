# frozen_string_literal: true

# Discover feed: public spots from anglers the current user follows. When the
# browser supplies lat/lng (geolocation), switches to distance-sorted public
# spots from anyone nearby.
class DiscoverController < ApplicationController
  RADIUS_METERS = 80_467 # ~50 miles

  def index
    @reference = reference_coords
    @spots = @reference ? nearby_spots : following_feed
  end

  private

  def following_feed
    Spot.public_spots
        .joins(:user_spots)
        .where(user_spots: { user_id: current_user.following.ids })
        .ordered
        .page(params[:page]).per(30)
  end

  def nearby_spots
    Spot.public_spots
        .where.not(id: current_user.spots.select(:id))
        .near(@reference[:lat], @reference[:lng], RADIUS_METERS)
        .page(params[:page]).per(30)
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
