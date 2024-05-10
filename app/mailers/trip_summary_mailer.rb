# frozen_string_literal: true

class TripSummaryMailer < ApplicationMailer
  default from: 'scott@spot2fish.com'

  def summary_email
    mail(to: 'scottmascio@gmail.com', subject: 'foo')
  end
end

# TripSummaryMailer.summary_email.deliver_now
