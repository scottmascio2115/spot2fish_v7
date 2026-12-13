# frozen_string_literal: true

# Renaming would orphan queued deliveries and the mailer's view folder.
class WelcomeEmailer < ApplicationMailer # rubocop:disable Rails/MailerName
  default from: 'scott@spot2fish.com'

  def send_welcome_email(user_id)
    @user = User.find(user_id)
    unsubscribable(@user)
    mail(to: @user.email, subject: 'Welcome to Spot2Fish!')
  end
end

# WelcomeEmailer.send_welcome_email(1).deliver_now
