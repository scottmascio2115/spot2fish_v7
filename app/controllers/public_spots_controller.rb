# frozen_string_literal: true

# Anonymous, crawlable fishing-spot pages — the core SEO surface. Every query
# derives from Spot.publicly_listed (public + not-under-review + not-smoke +
# not-deleted), so private or shared "honey holes" can never leak here, and views
# render display_lat/long with a nil viewer: exact for verified house spots
# (public piers/ramps), fuzzed for user-created public spots.
class PublicSpotsController < BasePublicController
  NEARBY_RADIUS_METERS = 80_000 # ~50 mi
  NEARBY_LIMIT = 6

  def index
    cache_public 1.hour
    @query = params[:q].to_s.strip
    scope = Spot.publicly_listed
    scope = scope.where('spots.name ILIKE ?', "%#{sanitize_sql_like(@query)}%") if @query.present?
    @spots_by_state = group_by_state(scope)
  end

  def show
    @spot = Spot.publicly_listed.find_by!(slug: params[:slug])
    return unless stale?(@spot, public: true)

    @nearby = nearby_spots(@spot)
    @species = species_caught_at(@spot)
  end

  def state
    cache_public 1.hour
    @state = matching_state(params[:state])
    raise ActiveRecord::RecordNotFound unless @state

    @spots = Spot.publicly_listed.where(state: @state).order(:name)
  end

  def city
    cache_public 1.hour
    @state = matching_state(params[:state])
    @city = matching_city(@state, params[:city]) if @state
    raise ActiveRecord::RecordNotFound unless @city

    @spots = Spot.publicly_listed.where(state: @state, city: @city).order(:name)
  end

  # Full-US clustered map page. Not cache_public: the view varies on
  # user_signed_in? (signed-in visitors see approx coords in marker popups).
  def map; end

  # Marker payload for the map. Coordinates use a nil viewer — exact for
  # verified house spots, fuzzed for user public spots, never owner-exact —
  # which keeps the JSON viewer-independent and safe to cache publicly.
  def map_data
    cache_public 1.hour
    spots = Spot.publicly_listed.select(:id, :name, :slug, :lat, :long, :city, :state, :visibility, :verified)
    render json: spots.map { |spot| map_marker(spot) }
  end

  private

  # States A–Z (nil-state "Other" group last) so the directory's letter nav
  # anchors line up with the section order.
  def group_by_state(scope)
    scope.order(:name)
         .group_by { |spot| spot.state.presence }
         .sort_by { |state, _spots| [state ? 0 : 1, state.to_s] }
         .to_h
  end

  def map_marker(spot)
    {
      name: spot.name,
      slug: spot.slug,
      # to_f: exact (verified) coords are BigDecimal, which renders as a JSON
      # string — and the map JS drops markers whose coords aren't numbers.
      lat: spot.display_lat(nil)&.to_f,
      lng: spot.display_long(nil)&.to_f,
      city: spot.city,
      state: spot.state,
      verified: spot.verified?
    }
  end

  # Hub URLs use parameterized location values (e.g. "north-carolina"); resolve
  # back to the stored value. Small sets, so an in-Ruby match is fine.
  def matching_state(param)
    matching_value(Spot.publicly_listed, :state, param)
  end

  def matching_city(state, param)
    matching_value(Spot.publicly_listed.where(state: state), :city, param)
  end

  def matching_value(scope, column, param)
    scope.distinct.pluck(column).compact.find { |value| value.parameterize == param }
  end

  def sanitize_sql_like(value)
    ActiveRecord::Base.sanitize_sql_like(value)
  end

  def nearby_spots(spot)
    Spot.publicly_listed
        .near(spot.display_lat(nil), spot.display_long(nil), NEARBY_RADIUS_METERS)
        .where.not(id: spot.id)
        .limit(NEARBY_LIMIT)
  end

  # Fish (not catch rows) with a public, non-under-review catch logged at this
  # spot — safe to surface publicly; links to the species pages.
  def species_caught_at(spot)
    Fish.joins(:catches)
        .merge(Catch.shared_publicly.not_under_review)
        .where(catches: { spot_id: spot.id })
        .distinct.ordered
  end
end
