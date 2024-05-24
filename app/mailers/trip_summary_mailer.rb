# frozen_string_literal: true

class TripSummaryMailer < ApplicationMailer
  default from: 'scott@spot2fish.com'

  def summary_email(trip_params)
    @user = User.find(trip_params[:user_id])
    @trip = Trip.find(trip_params[:trip_id])
    mail(to: @user.email, subject: 'Spot2Fish - You have been invited to a fishing trip')
  end
end

# TripSummaryMailer.summary_email(1).deliver_now
