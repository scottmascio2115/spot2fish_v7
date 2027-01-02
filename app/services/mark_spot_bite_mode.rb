# frozen_string_literal: true

# Mark Spot and bite mode as one flow (flag mark_spot_bite_mode): a spot just
# marked offers bite mode, and a mark made close to a spot the angler already
# has offers bite mode there instead of saving a duplicate. Both lead to bite
# mode, so without the bite_mode flag neither is offered.
module MarkSpotBiteMode
  # About 330 feet. The iOS app asks the phone for a position good to 100
  # meters (GeolocationComponent.swift), so two marks made while standing
  # still can land this far apart.
  RADIUS_METERS = 100

  DISTANCE_SQL = <<~SQL.squish.freeze
    earth_distance(
      ll_to_earth(spots.lat::double precision, spots.long::double precision),
      ll_to_earth(:lat, :long)
    )
  SQL

  module_function

  def enabled?(user)
    FeatureFlag.enabled?(:mark_spot_bite_mode, user) && FeatureFlag.enabled?(:bite_mode, user)
  end

  # The angler's own saved spot (co-owned included) nearest to the position,
  # or nil. Measured to the exact coordinates, which Spot.near never does, so
  # it must only ever search user.spots: for anyone else's spot the answer
  # would give away where it is.
  def saved_spot_near(user, lat, long)
    return unless enabled?(user)

    distance = Spot.sanitize_sql_for_conditions([DISTANCE_SQL, { lat: lat.to_f, long: long.to_f }])
    user.spots.where("#{distance} <= ?", RADIUS_METERS).order(Arel.sql(distance), :id).first
  end
end
