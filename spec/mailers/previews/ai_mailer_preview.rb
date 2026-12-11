# frozen_string_literal: true

class AiMailerPreview < ActionMailer::Preview
  def ai_email
    # Return the message; the preview UI renders it. Never deliver from a preview.
    AiMailer.ai_email(User.first!.id)
  end
end

# http://localhost:3000/rails/mailers/ai_mailer/ai_email
