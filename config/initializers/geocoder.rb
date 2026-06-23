# frozen_string_literal: true

# Reverse-geocoding for Spot coordinates -> city/state/country.
# Uses OpenStreetMap's Nominatim (no API key). Nominatim's usage policy asks for
# a descriptive User-Agent and limits requests to ~1/sec, so geocoding runs in a
# background job (GeocodeSpotJob) rather than inline on save.
Geocoder.configure(
  lookup: :nominatim,
  units: :mi,
  timeout: 5,
  http_headers: { 'User-Agent' => 'Spot2Fish (support@spot2fish.com)' }
)
