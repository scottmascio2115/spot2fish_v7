# frozen_string_literal: true

#
# TripSummaryKickoffJob -> AddUserToTrip -> SendTripSummary
#
# Not idempotent: a second run enqueues a second AddUserToTrip (push + email)
# per invitee, so it is never retried automatically.
class TripSummaryKickoffJob < ApplicationJob
  queue_as :default

  # The trip was deleted before the invites went out.
  discard_on ActiveRecord::RecordNotFound

  def perform(trip_id)
    trip = Trip.find(trip_id)

    trip.trip_emails.each do |trip_email|
      AddUserToTrip.perform_later({ user_email: trip_email.email })
    end
  end
end
