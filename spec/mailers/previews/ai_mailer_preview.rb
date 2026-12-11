# frozen_string_literal: true

class AiMailerPreview < ActionMailer::Preview
  def ai_email
    AiMailer.ai_email(1).deliver_now
  end
end

# http://localhost:3000/rails/mailers
