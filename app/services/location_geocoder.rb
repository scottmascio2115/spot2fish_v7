# frozen_string_literal: true

# Forward-geocodes a free-text location ("tampa", "lake george ny") into
# { lat:, lng: } via the geocoder gem (Nominatim). Nominatim expects ~1
# request/second, so results are cached aggressively and callers are
# rate-limited in rack-attack; hits live long, misses short so a transient
# Nominatim outage doesn't pin "not found" for a month.
class LocationGeocoder
  HIT_TTL = 30.days
  MISS_TTL = 1.hour
  NOT_FOUND = :not_found

  def self.coords_for(query)
    key = query.to_s.squish.downcase
    return if key.blank?

    cached = Rails.cache.read(cache_key(key))
    return cached == NOT_FOUND ? nil : cached if cached

    # Geocoder.search returns [] (and logs) on timeout/error — no rescue needed.
    result = Geocoder.search(key).first
    coords = result && { lat: result.latitude, lng: result.longitude }
    Rails.cache.write(cache_key(key), coords || NOT_FOUND, expires_in: coords ? HIT_TTL : MISS_TTL)
    coords
  end

  def self.cache_key(key)
    ['location_geocoder', key]
  end
end
