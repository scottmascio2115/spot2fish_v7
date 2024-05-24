# frozen_string_literal: true

class UserWelcomeJob
  include SuckerPunch::Job

  def perform(user_id)
    WelcomeEmailer.send_welcome_email(user_id).deliver_now
  end
end
