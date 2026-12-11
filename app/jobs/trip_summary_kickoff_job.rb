# frozen_string_literal: true

# Would start the trip-invite chain (TripSummaryKickoffJob -> AddUserToTrip:
# create the invitee's account, add them to the trip, push, email).
#
# Trip invites are switched off (Trip::INVITES_ENABLED), so nothing enqueues
# this job and, should one ever be run anyway, it does nothing: no account, no
# membership, no push, no email, no follow-up job.
class TripSummaryKickoffJob < ApplicationJob
  queue_as :default

  # The trip was deleted before the invites went out.
  discard_on ActiveRecord::RecordNotFound

  def perform(trip_id)
    return unless Trip::INVITES_ENABLED

    trip = Trip.find(trip_id)

    trip.trip_emails.each do |trip_email|
      AddUserToTrip.perform_later({ user_email: trip_email.email })
    end
  end
end
