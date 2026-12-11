# frozen_string_literal: true

# Referer can carry the previous page's query string — for a "near me" page
# that is the angler's coordinates — and Sentry sends request headers as they
# arrive. Keep the page, drop the query.
strip_referer_query = lambda do |event, _hint|
  headers = event.request&.headers
  headers['Referer'] = headers['Referer'].to_s.split('?').first if headers&.key?('Referer')
  event
end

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

  # send_default_pii stays at its default (false): no request body, cookies,
  # query string or user IP on events, and controller spans carry Rails'
  # filtered params (config/initializers/filter_parameter_logging.rb).
  #
  # Two things get past that and are closed here. Controller breadcrumbs record
  # the notification's `path`, which is the raw path with its query string, so
  # drop that key (controller, action and filtered params remain). And the
  # Referer header, handled above.
  breadcrumb_items = config.rails.active_support_logger_subscription_items
  %w[start_processing.action_controller process_action.action_controller].each do |name|
    breadcrumb_items[name] = Array(breadcrumb_items[name]) - [:path]
  end
  config.before_send = strip_referer_query
  config.before_send_transaction = strip_referer_query
end
