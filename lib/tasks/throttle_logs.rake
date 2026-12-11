# frozen_string_literal: true

namespace :throttle_logs do
  desc 'Delete ThrottleLog rows older than ThrottleLog::RETENTION (run daily)'
  task prune: :environment do
    deleted = ThrottleLog.prune!
    puts "Pruned #{deleted} throttle log(s) older than #{ThrottleLog::RETENTION.inspect}."
  end
end
