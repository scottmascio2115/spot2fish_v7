# frozen_string_literal: true

class AddUserToTrip
  include SuckerPunch::Job

  def perform(params)
    email = params[:user_email]

    random_password = SecureRandom.hex(8)

    user = User.find_or_create_by(email: 'user@example.com') do |u|
      u.password = random_password
      u.password_confirmation = random_password
    end

    trip = TripEmail.find_by(email: email).trip

    return unless trip

    trip.users << user
  end
end
