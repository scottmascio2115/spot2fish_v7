# frozen_string_literal: true

# One UTC day of Skipper usage against its caps, as counts: how many prompts
# were served, how many members and guests ran into their own cap, how close
# the rolling 24 hours came to the global cap, and how many answers failed
# (Azure refused, timed out or returned nothing usable).
#
# It only reads the caps (AiController) and the usage log (ThrottleLog); it
# changes no limit and stands in no request's way. Holds no prompt text, no
# user id and no address.
#
# Written from three places:
#   * AiController, when an answer fails: `record_answer_error`;
#   * OperationsCheck, every ten minutes: `observe!` keeps the day's peak and
#     raises the 80% alert, once a day;
#   * the daily recurring report (config/recurring.yml): `finalize!` fills in
#     the finished day's totals.
# Read by the admin AI usage page through AdminMetrics.
class SkipperDailyReport < ApplicationRecord
  # Share of the global daily cap at which an alert goes out. At 80% there is
  # still room to act (the cap only refuses prompts, it never fails anything),
  # and normal traffic is nowhere near it, so reaching it means a flood or a
  # product that outgrew its cap.
  ALERT_FRACTION = 0.8
  KEEP_FOR = 400.days

  validates :day, presence: true

  scope :recent, ->(days) { where(day: days.days.ago.to_date..).order(:day) }

  class << self
    def for_day(day)
      create_or_find_by!(day: day)
    end

    def global_limit
      AiController::GLOBAL_DAILY_PROMPT_LIMIT
    end

    def alert_threshold
      (global_limit * ALERT_FRACTION).ceil
    end

    # Prompts in the rolling 24 hours the global cap is measured against.
    def rolling_prompts(now: Time.current)
      ThrottleLog.where(timestamp: (now - 1.day)..now).count
    end

    # Counts one failed answer against today. Never raises: it is called while
    # a request is already handling a failure.
    def record_answer_error(now: Time.current)
      for_day(now.utc.to_date).increment!(:answer_errors)
    rescue StandardError => e
      Rails.logger.warn("[skipper-report] could not count an answer error: #{e.class}")
      nil
    end

    # Records how close the rolling window is to the global cap and alerts,
    # once per day, when it reaches ALERT_FRACTION of it.
    def observe!(now: Time.current)
      used = rolling_prompts(now: now)
      report = for_day(now.utc.to_date)
      report.update!(peak_global_prompts: used) if used > report.peak_global_prompts
      report.alert!(used, now) if used >= alert_threshold && report.cap_alerted_at.nil?
      report
    end

    # Fills in the totals for a finished day (yesterday by default), prunes old
    # rows and returns the report.
    def finalize!(day = Time.current.utc.to_date - 1, now: Time.current)
      report = for_day(day)
      report.update!(day_totals(day).merge(finalized_at: now))
      where(day: ...(day - KEEP_FOR)).delete_all
      Rails.logger.info("[skipper-report] #{report.summary}")
      report
    end

    private

    def day_totals(day)
      logs = ThrottleLog.where(timestamp: day.beginning_of_day.utc..day.end_of_day.utc)
      members = logs.where.not(user_id: nil)
      guests = logs.where(user_id: nil)
      {
        prompts: logs.count, signed_in_prompts: members.count, guest_prompts: guests.count,
        members_at_cap: at_cap(members, :user_id, AiController::USER_PROMPT_LIMIT),
        guests_at_cap: at_cap(guests, :ip, AiController::GUEST_PROMPT_LIMIT)
      }
    end

    # How many distinct members (or guest addresses) used their whole
    # allowance that day. A count, never the ids or addresses themselves.
    def at_cap(logs, column, limit)
      logs.group(column).having('COUNT(*) >= ?', limit).count.size
    end
  end

  def alert!(used, now)
    update!(cap_alerted_at: now)
    Sentry.capture_message(
      'Skipper usage has reached 80% of the global daily cap',
      level: :warning, fingerprint: %w[skipper-global-cap],
      tags: { alert: 'skipper_global_cap' },
      extra: { prompts_last_24h: used, global_daily_cap: self.class.global_limit, alert_at: self.class.alert_threshold }
    )
    Rails.logger.warn("[skipper-report] global cap alert: #{used} of #{self.class.global_limit} prompts in 24h")
  end

  def global_cap_pct
    limit = self.class.global_limit
    limit.zero? ? 0.0 : ((peak_global_prompts.to_f / limit) * 100).round(1)
  end

  def summary
    "day=#{day} prompts=#{prompts} signed_in=#{signed_in_prompts} guest=#{guest_prompts} " \
      "members_at_cap=#{members_at_cap} guests_at_cap=#{guests_at_cap} answer_errors=#{answer_errors} " \
      "peak_24h=#{peak_global_prompts}/#{self.class.global_limit}"
  end
end
