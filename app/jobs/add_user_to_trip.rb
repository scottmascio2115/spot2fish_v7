# frozen_string_literal: true

class AddUserToTrip
  include SuckerPunch::Job

  def perform(params)
    email = params[:user_email]
    trip = find_trip(params[:trip_id], email)
    return false unless trip

    user = find_or_create_user(email)
    add_user_to_trip(trip, user)
    PushNotifier.notify(user,
                        title: 'Trip invite',
                        body: "You've been added to #{trip.name}",
                        url: "/trips/#{trip.id}")
    send_trip_summary_emails(trip)
  end

  private

  # The invite names its trip. Looking the trip up by email alone returned the
  # first trip that address was ever invited to, so a repeat invitee was never
  # added to the new trip. The email-only lookup remains for callers that do
  # not pass a trip id.
  def find_trip(trip_id, email)
    return find_trip_by_email(email) if trip_id.blank?

    TripEmail.find_by(trip_id:, email:)&.trip
  end

  def find_trip_by_email(email)
    TripEmail.find_by(email:)&.trip
  end

  def find_or_create_user(email)
    User.find_or_create_by(email:) do |u|
      random_password = SecureRandom.hex(8)
      u.password = random_password
      u.password_confirmation = random_password
      u.agreed_to_terms = true
    end
  end

  def add_user_to_trip(trip, user)
    trip.users << user unless trip.users.exists?(user.id)
  end

  def send_trip_summary_emails(trip)
    TripSummaryMailer.summary_email(trip_id: trip.id).deliver_now
  end
end
