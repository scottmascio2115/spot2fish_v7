# frozen_string_literal: true

class WelcomeEmailer < ApplicationMailer
  default from: 'scott@spot2fish.com'

  def send_welcome_email(user_id)
    @user = User.find(user_id)
    mail(to: @user.email, subject: 'Welcome to Spot2Fish!')
  end
end

# WelcomeEmailer.send_welcome_email(1).deliver_now
