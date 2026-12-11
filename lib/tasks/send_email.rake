# frozen_string_literal: true

namespace :send_email do
  desc 'Send AI email'
  task ai_email_to_users: :environment do
    User.all.each do |u|
      AiMailer.ai_email(u.id).deliver_now
    end
  end
end
