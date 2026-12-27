# frozen_string_literal: true

# Error handler for the production Redis cache store.
#
# Rails' RedisCacheStore rescues Redis errors and carries on as if the cache
# were empty (reads miss, writes and increments return nil). That keeps the site
# up, but it also means Rack::Attack's throttle counters, which live in the
# cache, stop counting: during a Redis outage every throttle is off. The store's
# default handler only writes a log line, and sentry-rails ignores cache-store
# errors, so nobody is told.
#
# This handler makes the outage visible without changing what the store does:
# it logs a warning for every failure and sends the exception to Sentry at most
# once per REPORT_INTERVAL per process, so an outage cannot flood Sentry.
#
# Only the cache method name travels with the report. The handler is never
# given the cache key or value, and it does not forward `returning`.
module CacheErrorReporter
  REPORT_INTERVAL = 60 # seconds between Sentry reports, per process

  @mutex = Mutex.new
  @last_reported_at = nil
  @suppressed = 0

  class << self
    # Signature required by ActiveSupport::Cache::RedisCacheStore's
    # `error_handler:` option.
    def call(method:, exception:, returning: nil) # rubocop:disable Lint/UnusedMethodArgument -- RedisCacheStore's error_handler passes returning:, which the reporter does not need
      Rails.logger.warn("[cache] Redis cache #{method} failed: #{exception.class}: #{exception.message}")

      suppressed = claim_report_slot
      report(method, exception, suppressed) if suppressed
    rescue StandardError => e
      # A broken reporter must never turn a tolerated cache miss into a failed
      # request.
      Rails.logger.warn("[cache] could not report Redis cache failure: #{e.class}")
    end

    # Forget the rate-limit state (specs).
    def reset!
      @mutex.synchronize do
        @last_reported_at = nil
        @suppressed = 0
      end
    end

    private

    # Returns the number of failures swallowed since the last report when this
    # failure may be reported, or nil when it falls inside the quiet interval.
    def claim_report_slot
      @mutex.synchronize do
        now = monotonic_now
        quiet = @last_reported_at && now - @last_reported_at < REPORT_INTERVAL
        next (@suppressed += 1) && nil if quiet

        @last_reported_at = now
        suppressed = @suppressed
        @suppressed = 0
        suppressed
      end
    end

    def report(method, exception, suppressed)
      Sentry.capture_exception(
        exception,
        level: :warning,
        tags: { cache_method: method.to_s },
        extra: { failures_not_reported_since_last_report: suppressed }
      )
    end

    def monotonic_now
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end
  end
end
