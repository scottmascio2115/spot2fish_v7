# frozen_string_literal: true

class TripSummaryMailerPreview < ActionMailer::Preview
  def summary_email
    # Return the message; the preview UI renders it. Never deliver from a preview.
    # Prefer a trip that has members so the recipient list is populated.
    trip = Trip.joins(:users).first || Trip.first!
    TripSummaryMailer.summary_email(trip.id)
  end
end

# http://localhost:3000/rails/mailers/trip_summary_mailer/summary_email
