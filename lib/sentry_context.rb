# frozen_string_literal: true

# What every Sentry event says about where it came from, so an agent can ask
# "which release, which request, which job?" without opening a dashboard:
#
#   release      the commit this process was built from (AppRevision), set on
#                the SDK configuration at boot. The SDK guesses it on its own
#                when the platform exports the commit; this covers the build's
#                REVISION file too, and keeps it the same value /up/revision
#                reports.
#   environment  set by the SDK from RAILS_ENV.
#   request_id   tagged by the SDK for any event raised inside a request; the
#                same id is on every log line of that request (StructuredLog).
#   job_class,   tagged here for events raised or reported inside a job, from
#   queue        the context sentry-rails keeps while a job runs.
#
# It also replaces the literals in any SQL text an event carries (see
# `scrub_breadcrumbs`), and takes job arguments off events. The SDK leaves them out while
# send_default_pii is false; this makes that hold whatever the setting, since
# arguments here carry email addresses, push text and comment text.
#
# Installed by config/initializers/sentry_context.rb as a wrapper around
# whatever `before_send` config/initializers/sentry.rb configured, so the two
# files can change independently.
module SentryContext
  module_function

  # Errors and transactions keep sharing one hook when they did before.
  def install(configuration, revision: AppRevision.current)
    configuration.release = revision unless revision == AppRevision::UNKNOWN
    errors = configuration.before_send
    transactions = configuration.before_send_transaction
    configuration.before_send = wrap(errors)
    configuration.before_send_transaction = transactions.equal?(errors) ? configuration.before_send : wrap(transactions)
  end

  def wrap(inner)
    lambda do |event, hint|
      decorate(event)
      inner ? inner.call(event, hint) : event
    end
  end

  def decorate(event)
    tag_job(event)
    event.extra.delete(:arguments) if event.respond_to?(:extra) && event.extra.is_a?(Hash)
    scrub_breadcrumbs(event)
    scrub_spans(event)
    event
  end

  def tag_job(event)
    job = event.contexts[:active_job] if event.respond_to?(:contexts)
    return unless job.is_a?(Hash)

    event.tags[:job_class] ||= job[:job_class] if job[:job_class]
    event.tags[:queue] ||= job[:queue] if job[:queue]
  end

  # SQL text travels with events twice: as a breadcrumb for every query that
  # ran before an error, and as the description of every query span in a
  # traced request. Most queries use bind parameters and show `$1`, but some
  # are built with their values written into the text. The "near me" search is
  # one (Spot.near puts the angler's position into the SQL), so the text is
  # sent with every literal replaced.
  def scrub_breadcrumbs(event)
    crumbs = event.breadcrumbs if event.respond_to?(:breadcrumbs)
    return unless crumbs.respond_to?(:each)

    crumbs.each { |crumb| scrub_breadcrumb(crumb) }
  end

  def scrub_breadcrumb(crumb)
    data = crumb.data if crumb.respond_to?(:data)
    return unless data.is_a?(Hash)

    SQL_KEYS.each { |key| data[key] = scrub_sql(data[key]) if data[key].is_a?(String) }
  end

  def scrub_spans(event)
    spans = event.spans if event.respond_to?(:spans)
    Array(spans).each do |span|
      next unless span.is_a?(Hash) && span[:op].to_s.start_with?('db')

      span[:description] = scrub_sql(span[:description]) if span[:description].is_a?(String)
    end
  end

  SQL_KEYS = [:sql, 'sql'].freeze
  QUOTED_LITERAL = /'(?:[^']|'')*'/
  DECIMAL_LITERAL = /-?\b\d+\.\d+\b/

  # The statement with its quoted strings and decimal numbers replaced: its
  # shape (tables, columns, ids, limits) stays readable.
  def scrub_sql(sql)
    sql.gsub(QUOTED_LITERAL, "'?'").gsub(DECIMAL_LITERAL, '?')
  end
end
