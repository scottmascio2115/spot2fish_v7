# frozen_string_literal: true

class AiMailer < ApplicationMailer
  default from: 'scott@spot2fish.com'

  def ai_email(user_id)
    @user = User.find(user_id)
    unsubscribable(@user)
    mail(to: @user.email,
         subject: 'Spot2fish - 🎣 Introducing Skipper Your AI Fishing Guide by Spot2fish 🌊')
  end
end

# AiMailer.ai_email(1).deliver_now
