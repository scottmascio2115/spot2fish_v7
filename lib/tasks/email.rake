# frozen_string_literal: true

namespace :email do
  desc 'Broadcast feature-announcement email to enrolled members not yet sent (idempotent; safe to re-run)'
  task feature_announcement: :environment do
    result = FeatureAnnouncementBroadcast.run(logger: ->(line) { warn line })
    puts "Feature-announcement: sent #{result.sent} member(s); #{result.failed} failed (re-run to retry)."
  end
end
