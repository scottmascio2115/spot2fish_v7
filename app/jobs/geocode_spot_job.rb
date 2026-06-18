# frozen_string_literal: true

# Reverse-geocodes a spot's coordinates into its city/state/country columns so
# the feed can show a human-readable location instead of bare decimals. Runs in
# the background to respect Nominatim's ~1 req/sec usage policy and to keep spot
# saves fast. No-ops if the spot is gone or already has a city.
class GeocodeSpotJob
  include SuckerPunch::Job

  def perform(spot_id)
    spot = Spot.find_by(id: spot_id)
    return if spot.nil? || spot.city.present?

    spot.reverse_geocode
    spot.save if spot.changed?
  rescue StandardError => e
    Rails.logger.warn("GeocodeSpotJob failed for spot #{spot_id}: #{e.message}")
  end
end
