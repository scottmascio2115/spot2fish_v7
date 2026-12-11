# frozen_string_literal: true

namespace :send_email do
  desc 'Send AI email'
  task ai_email_to_users: :environment do
    # Marketing mail: only real members who are still enrolled (same audience
    # rule as FeatureAnnouncementBroadcast), never anyone who unsubscribed.
    User.real.where(email_enrolled: true).where.not(email: [nil, '']).find_each do |u|
      AiMailer.ai_email(u.id).deliver_now
    end
  end
end
