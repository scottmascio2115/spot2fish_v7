# frozen_string_literal: true

Sentry.init do |config|
  config.breadcrumbs_logger = [:active_support_logger]
  config.dsn = ENV['SENTRY_DSN']
  # Share of requests traced for performance monitoring (0.0-1.0). Defaults to
  # 10%; set SENTRY_TRACES_SAMPLE_RATE=1.0 to trace every request, 0 to trace
  # none. Error reporting is not sampled by this.
  config.traces_sample_rate = ENV.fetch('SENTRY_TRACES_SAMPLE_RATE', '0.1').to_f
end
