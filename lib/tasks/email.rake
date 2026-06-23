# frozen_string_literal: true

namespace :email do
  desc 'Broadcast the feature-announcement email to every opted-in member (one-shot; re-running re-sends)'
  task feature_announcement: :environment do
    scope = User.where(email_enrolled: true).where.not(email: [nil, ''])
    count = 0
    scope.find_each do |user|
      FeatureAnnouncementJob.perform_async(user.id)
      count += 1
    end
    puts "Enqueued feature-announcement email for #{count} member(s)."
  end
end
