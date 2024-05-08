# frozen_string_literal: true

class AddUserToTrip
  include SuckerPunch::Job

  def perform(params)
    email = params[:user_email]

    trip = TripEmail.find_by(email: email)&.trip

    return false unless trip

    random_password = SecureRandom.hex(8)

    user = User.find_or_create_by(email: email) do |u|
      u.password = random_password
      u.password_confirmation = random_password
      u.agreed_to_terms = true
      u.email_enrolled = true
    end

    trip.users << user
  end
end
