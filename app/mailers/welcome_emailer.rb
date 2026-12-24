# frozen_string_literal: true

class WelcomeEmailer < ApplicationMailer # rubocop:disable Rails/MailerName -- naming only: UserWelcomeJob, the admin preview and app/views/welcome_emailer all use this name
  default from: 'scott@spot2fish.com'

  def send_welcome_email(user_id)
    @user = User.find(user_id)
    unsubscribable(@user)
    mail(to: @user.email, subject: 'Welcome to Spot2Fish!')
  end
end

# WelcomeEmailer.send_welcome_email(1).deliver_now
