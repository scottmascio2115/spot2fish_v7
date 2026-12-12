# frozen_string_literal: true

# The feed's "Public Spots" tab: resolves the searched location (explicit
# lat/lng from the geolocation button beats a typed query, which forward-
# geocodes via LocationGeocoder) and builds the spot scope — distance-ordered
# within ~50 miles when located, newest-first browse of everything otherwise.
class PublicSpotSearch
  # Same ~50 mile radius as Discover's "find spots near me".
  RADIUS_METERS = 80_467

  def initialize(viewer, params)
    @viewer = viewer
    @params = params
  end

  # nil when no usable location was given (including a geocode miss), so the
  # tab falls back to browsing instead of going empty.
  def coords
    return @coords if defined?(@coords)

    @coords = coords_from_params || coords_from_query
  end

  def geocode_failed?
    coords # resolve first
    @geocode_failed == true
  end

  def results
    scope = Spot.publicly_listed
                .where.not(id: hidden_spot_ids)
                .includes(:likes, :spot_shares, users: { avatar_attachment: :blob })
    coords ? scope.near(coords[:lat], coords[:lng], RADIUS_METERS) : scope.ordered
  end

  private

  # Never the viewer's own spots, and never those of an angler the viewer has
  # a block with, either way (the spot's page would not open for them).
  def hidden_spot_ids
    UserSpot.spot_ids_of([@viewer.id] + @viewer.blocked_either_way_ids)
  end

  def coords_from_params
    return if @params[:lat].blank? || @params[:lng].blank?

    { lat: Float(@params[:lat]), lng: Float(@params[:lng]) }
  rescue ArgumentError, TypeError
    nil
  end

  def coords_from_query
    return if @params[:q].blank?

    coords = LocationGeocoder.coords_for(@params[:q])
    @geocode_failed = coords.nil?
    coords
  end
end
