# frozen_string_literal: true

class ThrottleLog < ApplicationRecord
  # Usage limits only look back 24h, but the admin AI-usage charts read this
  # table for their 30-day trends (AdminMetrics), so keep a month plus a day of
  # slack and delete the rest to bound table growth. Run daily in production:
  # `rake throttle_logs:prune`.
  RETENTION = 31.days

  def self.prune!(older_than: RETENTION.ago)
    where(timestamp: ...older_than).delete_all
  end
end
