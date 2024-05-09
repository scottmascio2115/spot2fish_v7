# frozen_string_literal: true

class AddUserToTrip
  include SuckerPunch::Job

  def perform(params)
    email = params[:user_email]
    trip = TripEmail.find_by(email:)&.trip
    return false unless trip

    random_password = SecureRandom.hex(8)

    user = User.find_or_create_by(email:) do |u|
      u.password = random_password
      u.password_confirmation = random_password
      u.agreed_to_terms = true
    end

    trip.users << user

    trip.reload.users.each do |user|
      SendTripSummaryEmail.perform(user.id)
    end
  end
end
