# frozen_string_literal: true

class AddUserToTrip
  include SuckerPunch::Job

  def perform(params)
    email = params[:user_email]
    trip = find_trip_by_email(email)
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

  # Idempotent: a repeat invite (or a re-run job) must not add a second
  # trip_users row. The unique index backs this up if two jobs race.
  def add_user_to_trip(trip, user)
    trip.users << user unless trip.users.exists?(user.id)
  rescue ActiveRecord::RecordNotUnique
    nil
  end

  def send_trip_summary_emails(trip)
    TripSummaryMailer.summary_email(trip_id: trip.id).deliver_now
  end
end
