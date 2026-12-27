# frozen_string_literal: true

# The trip forecast journey's trip (S2F-081): one that already exists, with
# dates counted from today. The trips journey makes its own through the form.
module E2eBackdoor
  module_function

  # payload: { name:, creator_id:, spots: [names], start_in_days:, end_in_days: }
  # -- a trip of the creator's own spots, days counted from today (UTC).
  def trip(payload)
    creator = User.find(payload.fetch('creator_id'))
    trip = Trip.create!(name: payload.fetch('name'), creator: creator, user_ids: [creator.id],
                        start_date: days_from_today(payload.fetch('start_in_days'), 9),
                        end_date: days_from_today(payload.fetch('end_in_days'), 17))
    # Added in the payload's order, so a journey can add them out of name order;
    # the trip page lists them by name (Trip#ordered_spots).
    payload.fetch('spots').each { |name| trip.spots << creator.spots.find_by!(name: name) }
    { id: trip.id }
  end

  def days_from_today(days, hour)
    Time.current.utc.beginning_of_day + days.days + hour.hours
  end
end
