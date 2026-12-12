# frozen_string_literal: true

# A latitude/longitude pair taken from a URL ("spots near here"), as
# `{ lat:, lng: }` floats, or nil when it is not a point on the globe.
#
# `Float()` alone is not enough: it accepts '1e400', which is Infinity, and
# the distance query (Spot.near) writes the numbers it is given into SQL.
module ReferencePoint
  LATITUDES = (-90.0..90.0)
  LONGITUDES = (-180.0..180.0)

  def self.parse(lat, lng)
    point = { lat: Float(lat), lng: Float(lng) }
    point if LATITUDES.cover?(point[:lat]) && LONGITUDES.cover?(point[:lng])
  rescue ArgumentError, TypeError
    nil
  end
end
