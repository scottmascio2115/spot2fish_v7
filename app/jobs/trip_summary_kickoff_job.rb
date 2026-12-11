# frozen_string_literal: true

#
# TripSummaryKickoffJob -> AddUserToTrip -> SendTripSummary

class TripSummaryKickoffJob
  include SuckerPunch::Job

  def perform(trip_id)
    trip = Trip.find(trip_id)

    trip.trip_emails.each do |trip_email|
      AddUserToTrip.perform_async({ trip_id: trip.id, user_email: trip_email.email })
    end
  end
end
