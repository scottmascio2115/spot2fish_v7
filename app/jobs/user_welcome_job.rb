# frozen_string_literal: true

# Sends the welcome email once a new angler confirms their address.
#
# Sends an email, so it is never retried automatically (a second run would send
# a second email); a delivery failure is kept as a failed execution.
class UserWelcomeJob < ApplicationJob
  queue_as :default

  # The account was deleted before the email went out.
  discard_on ActiveRecord::RecordNotFound

  def perform(user_id)
    WelcomeEmailer.send_welcome_email(user_id).deliver_now
  end
end
