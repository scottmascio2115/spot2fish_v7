# frozen_string_literal: true

namespace :email do
  desc 'Broadcast feature-announcement email to enrolled members not yet sent (idempotent; safe to re-run)'
  task feature_announcement: :environment do
    result = FeatureAnnouncementBroadcast.run(logger: ->(line) { warn line })
    puts "Feature-announcement: sent #{result.sent} member(s); #{result.failed} failed (re-run to retry)."
  end

  desc 'Broadcast iOS-app-announcement email to enrolled members & prospects not yet sent (idempotent; safe to re-run)'
  task ios_announcement: :environment do
    result = IosAnnouncementBroadcast.run(logger: ->(line) { warn line })
    puts "iOS-announcement: sent #{result.sent} recipient(s); #{result.failed} failed (re-run to retry)."
  end
end
