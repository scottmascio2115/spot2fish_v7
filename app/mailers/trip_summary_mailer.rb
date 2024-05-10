# frozen_string_literal: true

class TripSummaryMailer < ApplicationMailer
  default from: 'scott@spot2fish.com'

  def summary_email(user_id)
    @user = User.find(user_id)
    mail(to: @user.email, subject: 'foo')
  end
end

# TripSummaryMailer.summary_email(1).deliver_now
