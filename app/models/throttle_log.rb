# frozen_string_literal: true

class ThrottleLog < ApplicationRecord
  # Usage limits only look back 24h, so anything older is dead weight. Keep a
  # small buffer (2 days) and delete the rest to bound table growth. Schedule
  # this (cron / recurring job) — e.g. `ThrottleLog.prune!` daily.
  def self.prune!(older_than: 2.days.ago)
    where(timestamp: ...older_than).delete_all
  end
end
