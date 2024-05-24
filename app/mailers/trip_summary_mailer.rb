# frozen_string_literal: true

class TripSummaryMailer < ApplicationMailer
  default from: 'scott@spot2fish.com'

  def summary_email(trip_id)
    @trip = Trip.find(trip_id)
    mail(to: @trip.users.pluck(:email), subject: 'Spot2Fish - You are invited to a fishing trip!')
  end
end

# TripSummaryMailer.summary_email(1).deliver_now
