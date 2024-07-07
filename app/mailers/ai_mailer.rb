# frozen_string_literal: true

class AiMailer < ApplicationMailer
  default from: 'scott@spot2fish.com'

  def ai_email(user_id)
    @user = User.find(user_id)
    mail(to: @user.email, subject: 'Spot2fish - 🎣 Exciting News for Fishing Enthusiasts! Introducing Alfred Your AI Fishing Guide by Spot2fish 🌊')
  end
end

# AiMailer.ai_email(1).deliver_now
