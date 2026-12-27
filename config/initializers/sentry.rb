# frozen_string_literal: true

# Several kinds of value must not leave the app inside an event, and the SDK's own
# settings do not cover every place they turn up.
#
# Query strings: a URL can carry coordinates (a "near me" page puts the
# angler's position there). The SDK already drops the query from the request
# URL and, since 7.0, from the controller span. One place still gets one: a
# controller span's `path` if the app (or Devise's failure app) rewrites the
# request path to a URL that includes its query string.
#
# The previous page: we do not store its address (S2F-168). The SDK sends the
# Referer header as it arrives, so the hook below removes it. A redirect
# breadcrumb records the target, which redirect_back_or_to takes from the
# Referer; that is switched off in the init block below.
#
# Cache keys: Rack::Attack's keys contain the client IP and the email a sign-in
# was attempted for, and the geocoder's contain what the angler typed. Traced
# requests record every cache operation as a span with the key in its data.
# (Breadcrumbs record keys too; that is switched off in the init block below.)
#
# Rails.error context: an error reported through Rails.error (see the init
# block) arrives with the reporter's context attached as the "rails.error"
# context: whatever the caller passed, plus the controller or job Rails was
# running. A caller can put anything there (an address, a position, a token),
# so only the shape of it is sent: an integer, boolean, symbol or time as it
# is, any other object as its class name, and every string, float, hash and
# array as "[Filtered]".
#
# Shared catch links: whoever holds /c/<token> can open that catch. The raw path
# is the request URL and a span's `path`, and Sentry also names a request by it
# until a controller runs (a throttled or unrouted request). Everything after
# /c/ is filtered, wherever an address can be, exception messages included; the
# action name still tells the page from its photo. The token opens the catch
# whatever stands in front of it, so at any other address it is filtered by its
# own shape: two dashes, plain or as %2D, and 64 hex digits.
#
# From sentry-ruby 7.1 an exception raised in these hooks drops the event
# instead of propagating, so they only ever touch values that are present.
strip_query = ->(url) { url.to_s.scrub.split('?').first }

share_link = %r{((?:/|%2f)c(?:/|%2f)+)[^?#\s]+}i
# The look-behind keeps a long run of dashes from being scanned again from every
# character.
share_token = %r{(?<![^/?#\s])[^/?#\s]*(?:-|%2D){2}\h{64}}i
filter_link = lambda do |value|
  case value
  when String then value.scrub.gsub(share_link, '\1[Filtered]').gsub(share_token, '[Filtered]')
  when Hash then value.transform_values(&filter_link)
  when Array then value.map(&filter_link)
  else value
  end
end

context_shape = lambda do |value|
  case value
  when Integer, Symbol, true, false, nil then value
  when Time, Date then value.iso8601
  when String, Float, Hash, Array then '[Filtered]'
  when Module then value.name
  else value.class.name
  end
end

scrub_event = lambda do |event, _hint|
  headers = event.request&.headers
  headers.delete('Referer') if headers.is_a?(Hash)
  event.request.url = filter_link.call(event.request.url) if event.request
  event.transaction = filter_link.call(event.transaction) if event.respond_to?(:transaction)

  exceptions = event.respond_to?(:exception) ? event.exception&.values : nil
  Array(exceptions).each { |exception| exception.value = filter_link.call(exception.value) }

  crumbs = event.respond_to?(:breadcrumbs) ? event.breadcrumbs : nil
  crumbs = [] unless crumbs.respond_to?(:each)
  crumbs.each do |crumb|
    next unless crumb.is_a?(Sentry::Breadcrumb)

    crumb.message = filter_link.call(crumb.message)
    crumb.data = filter_link.call(crumb.data)
  end

  contexts = event.respond_to?(:contexts) ? event.contexts : nil
  if contexts.is_a?(Hash) && contexts['rails.error'].is_a?(Hash)
    contexts['rails.error'] = contexts['rails.error'].transform_values(&context_shape)
  end

  spans = event.respond_to?(:spans) ? event.spans : nil
  Array(spans).each do |span|
    next unless span.is_a?(Hash)

    span[:description] = filter_link.call(span[:description]) if span.key?(:description)
    data = span[:data]
    next unless data.is_a?(Hash)

    data[:path] = strip_query.call(data[:path]) if data.key?(:path)
    data.delete('cache.key')
    span[:data] = filter_link.call(data)
  end

  event
end

Sentry.init do |config|
  config.breadcrumbs_logger = [:active_support_logger]
  config.dsn = ENV.fetch('SENTRY_DSN', nil)
  # Share of requests traced for performance monitoring (0.0-1.0). Defaults to
  # 10%; set SENTRY_TRACES_SAMPLE_RATE=1.0 to trace every request, 0 to trace
  # none. Error reporting is not sampled by this. A non-number or a number
  # outside 0.0-1.0 falls back to 10% with a boot warning (EnvNumber); it is
  # never clamped, so a typo cannot turn on tracing for every request.
  config.traces_sample_rate = EnvNumber.float(
    ENV.fetch('SENTRY_TRACES_SAMPLE_RATE', nil), name: 'SENTRY_TRACES_SAMPLE_RATE', default: 0.1, range: 0.0..1.0
  )
  # sentry-ruby 6+ skips transactions for 301, 305-399 and 401-404 responses by
  # default. Keep tracing them, as before the upgrade, so 404 and auth-failure
  # rates stay visible in performance data. Delete this line to take the
  # upstream default and send fewer transactions.
  config.trace_ignore_status_codes = []

  # send_default_pii stays at its default (false): no request body, cookies,
  # query string or user IP on events. sentry-ruby 7 derives its finer-grained
  # `data_collection` settings from it; none of those is changed here.
  #
  # What gets past that is closed here and in the hooks above:
  #   * Controller breadcrumbs record the notification's `path`, the raw path
  #     with its query string: drop that key (controller, action, format and
  #     method remain).
  #   * Redirect breadcrumbs record the target's address, which can be the page
  #     the visitor came from: drop it (status remains).
  #   * Cache breadcrumbs record the cache key: drop it (store and hit remain).
  breadcrumb_items = config.rails.active_support_logger_subscription_items
  %w[start_processing.action_controller process_action.action_controller].each do |name|
    breadcrumb_items[name] = Array(breadcrumb_items[name]) - [:path]
  end
  redirect_items = breadcrumb_items['redirect_to.action_controller']
  breadcrumb_items['redirect_to.action_controller'] = Array(redirect_items) - [:location]
  breadcrumb_items.each_key do |name|
    next unless name.start_with?('cache_') || name.end_with?('_fragment.action_controller',
                                                             '_fragment?.action_controller')

    breadcrumb_items[name] = Array(breadcrumb_items[name]) - [:key]
  end
  # Off by default in sentry-rails, which left every error the app or a gem
  # hands to Rails.error (Rails.error.report / handle / record, Solid Queue's
  # thread and recurring-task errors) out of Sentry: reported, then seen by
  # nobody. On, sentry-rails subscribes to the Rails error reporter. An
  # exception Sentry has already captured is not sent twice (the SDK marks the
  # object), and cache-store failures still go through CacheErrorReporter only
  # (the subscriber skips that source).
  config.rails.register_error_subscriber = true
  config.before_send = scrub_event
  config.before_send_transaction = scrub_event
end
