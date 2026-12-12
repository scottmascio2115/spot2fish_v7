# frozen_string_literal: true

require 'sentry/test_helper'

# Examples tagged `:sentry_capture` run the real SDK pipeline (scope, event
# building, data collection rules, before_send hooks) with Sentry's
# DummyTransport in place of the network: whatever would be sent is collected
# in memory instead. `sentry_traces: 1.0` in the metadata turns tracing on for
# the example; the default is off so only error events are collected.
module SentryCapture
  include Sentry::TestHelper

  def sentry_error_events
    sentry_events.grep_v(Sentry::TransactionEvent)
  end

  def sentry_transactions
    sentry_events.grep(Sentry::TransactionEvent)
  end

  # The event as it is serialised into the envelope: plain JSON data.
  def sent(event)
    JSON.parse(JSON.generate(event.to_h))
  end

  # sentry-rails only subscribes its span recorders (SQL, views, cache, storage)
  # at boot when a DSN is set, which the test environment never has. Traced
  # examples switch them on, as they are in production.
  def self.with_tracing_subscribers(enabled)
    return yield unless enabled

    begin
      subscribe_tracing
      yield
    ensure
      # The recorders stay subscribed: outside a transaction they do nothing,
      # and the SDK's own unsubscribe works by event name, which removes every
      # other subscriber to `sql.active_record` and the rest (the breadcrumb
      # logger, Rails' log subscribers) for whatever runs next.
      Sentry::Rails::Tracing.remove_active_support_notifications_patch
    end
  end

  def self.subscribe_tracing
    tracing = Sentry::Rails::Tracing
    tracing.register_subscribers(Sentry.configuration.rails.tracing_subscribers)
    tracing.subscribe_tracing_events
    tracing.patch_active_support_notifications
  end

  SOURCE_CONTEXT_KEYS = %w[pre_context context_line post_context].freeze

  # Everything collected, as one JSON string, for "this value appears nowhere".
  # Stack frames quote the source around each line, and for frames inside a
  # spec that source is the spec itself, literals included; that is our own
  # code, not request data, so it is left out of the search.
  def everything_sent
    Payload.new(JSON.generate(without_source_context(sentry_events.map { |event| sent(event) })))
  end

  # The payload is full of random ids, process ids and timestamps, so a short
  # run of digits is in there by chance every so often: "does not include
  # '7781'" then fails on a commit that leaked nothing. Asking is refused
  # outright; search for words, or for a number too long to occur by chance.
  class Payload < String
    SHORT_NUMBER = /\A\d{1,11}\z/

    def include?(needle)
      if needle.is_a?(String) && needle.match?(SHORT_NUMBER)
        raise ArgumentError, "#{needle.inspect} can occur in a random id or timestamp by chance; " \
                             'search for words or a longer number (docs/test_reliability.md)'
      end

      super
    end
  end

  def without_source_context(value)
    case value
    when Hash then value.except(*SOURCE_CONTEXT_KEYS).transform_values { |v| without_source_context(v) }
    when Array then value.map { |v| without_source_context(v) }
    else value
    end
  end
end

RSpec.configure do |config|
  config.include SentryCapture, :sentry_capture

  config.around(:each, :sentry_capture) do |example|
    # setup_sentry_test swaps in clients built on a copy of the configuration
    # and its teardown leaves one of them bound; put the app's own client back
    # so the rest of the suite sees the configuration the initializer made.
    main_hub = Sentry.get_main_hub
    app_client = main_hub.current_client
    traces = example.metadata.fetch(:sentry_traces, 0.0)
    setup_sentry_test { |sentry| sentry.traces_sample_rate = traces }
    SentryCapture.with_tracing_subscribers(traces.positive?) { example.run }
  ensure
    teardown_sentry_test
    main_hub.bind_client(app_client)
    # A request leaves this thread on a clone of the main hub taken while the
    # test client was bound; take a fresh one.
    Sentry.clone_hub_to_current_thread
  end
end
