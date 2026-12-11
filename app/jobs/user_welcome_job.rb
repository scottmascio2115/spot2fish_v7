# frozen_string_literal: true

# Sends the welcome email once a new angler confirms their address.
#
# Sends an email, so it only retries errors that mean nothing was sent (a retry
# after a half-finished delivery would send a second email); any other failure
# is reported to Sentry and dropped -- see ApplicationJob.
class UserWelcomeJob < ApplicationJob
  queue_as :default
  retry_transient(*MAIL_TRANSIENT_ERRORS)

  # The account was deleted before the email went out.
  discard_on ActiveRecord::RecordNotFound

  def perform(user_id)
    WelcomeEmailer.send_welcome_email(user_id).deliver_now
  end
end
