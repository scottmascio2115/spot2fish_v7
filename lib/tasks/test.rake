# frozen_string_literal: true

# rails test:system:chrome

namespace :send_email do
  desc 'Send AI email'
  task ai_email_to_users: :environment do
    User.all.each do |u|
      AiMailer.ai_email(u.id).deliver_now
    end
  end
end

# namespace :send_email do
#   desc 'Prints "something" five times'
#   task :ai_email_to_dummy_users do
#     DummyUser.each do |u|
#       AiMailer.ai_email(user.id).deliver_now
#     end
#   end
# end
