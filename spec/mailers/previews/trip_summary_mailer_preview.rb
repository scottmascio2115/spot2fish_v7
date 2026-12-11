# frozen_string_literal: true

class TripSummaryMailerPreview < ActionMailer::Preview
  def summary_email
    TripSummaryMailer.summary_email(1).deliver_now
  end
end

# http://localhost:3000/rails/mailers/trip_summary_mailer/summary_emaill
