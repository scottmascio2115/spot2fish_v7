# frozen_string_literal: true

Sentry.init do |config|
  config.breadcrumbs_logger = [:active_support_logger]
  config.dsn = ENV['SENTRY_DSN']
  # Share of requests traced for performance monitoring (0.0-1.0). Defaults to
  # 10%; set SENTRY_TRACES_SAMPLE_RATE=1.0 to trace every request, 0 to trace
  # none. Error reporting is not sampled by this.
  config.traces_sample_rate = ENV.fetch('SENTRY_TRACES_SAMPLE_RATE', '0.1').to_f
  # sentry-ruby 6+ skips transactions for 301, 305-399 and 401-404 responses by
  # default. Keep tracing them, as before the upgrade, so 404 and auth-failure
  # rates stay visible in performance data. Delete this line to take the
  # upstream default and send fewer transactions.
  config.trace_ignore_status_codes = []
end
