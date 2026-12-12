# frozen_string_literal: true

# Reverse-geocodes a spot's coordinates into its city/state/country columns so
# the feed can show a human-readable location instead of bare decimals. Runs in
# the background to respect Nominatim's ~1 req/sec usage policy and to keep spot
# saves fast. No-ops if the spot is gone or already has a city — unless
# `refresh: true`, which the spot passes when its coordinates moved and the
# stored location now describes the old place.
#
# Idempotent (a second run finds the city already set, or looks the same
# coordinates up again), so it is safe to re-run after a killed worker. Errors
# are logged and swallowed as before -- `rake spots:backfill_locations` is the
# catch-up path -- so there is nothing for `retry_on` to act on.
class GeocodeSpotJob < ApplicationJob
  queue_as :default
  # Cosmetic catch-up work: let moderation and notifications go first.
  queue_with_priority 10
  self.recover_after_process_death = true

  LOCATION_COLUMNS = %i[city state country].freeze

  def perform(spot_id, refresh: false)
    spot = Spot.find_by(id: spot_id)
    return if spot.nil?
    return if spot.city.present? && !refresh

    refresh ? refresh_location(spot) : spot.reverse_geocode
    spot.save if spot.changed?
  rescue StandardError => e
    # Deliberately not reported to Sentry: a geocoder error can quote the
    # lookup (the spot's exact coordinates), which must not leave the app. The
    # spot keeps its blank location and `rake spots:backfill_locations` is the
    # catch-up; only the error's class goes in the log.
    Rails.logger.warn("GeocodeSpotJob failed for spot #{spot_id}: #{e.class}")
  end

  private

  # The geocoding block only fills blank columns, so look the new coordinates
  # up against a cleared location. If the lookup comes back empty, put the old
  # values back: a stale label beats wiping one on a geocoder hiccup.
  def refresh_location(spot)
    previous = spot.slice(*LOCATION_COLUMNS)
    spot.assign_attributes(LOCATION_COLUMNS.index_with { nil })
    spot.reverse_geocode
    spot.assign_attributes(previous) if LOCATION_COLUMNS.all? { |column| spot[column].blank? }
  end
end
