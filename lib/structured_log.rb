# frozen_string_literal: true

require 'json'
require 'logger'
require 'openssl'
require 'active_support'
require 'active_support/logger'
require 'active_support/log_subscriber'
require 'active_support/parameter_filter'
require 'rails/rack/logger'
require_relative 'app_revision'
require_relative 'share_link_filter'

# Production logs as one JSON object per line, so an agent (or a log drain) can
# filter them instead of reading prose:
#
#   {"time":"...","level":"INFO","env":"production","revision":"a3f1c9e07b2d",
#    "request_id":"...","event":"request","method":"GET","path":"/fishing-spots",
#    "route":"public_spots#index","format":"html","status":200,
#    "duration_ms":41.3,"db_ms":6.2,"view_ms":28.9,"user":"u_5f2a91c0b7de"}
#
# Every line carries the time, level, environment, release revision and, inside
# a request, the request id. Anything logged as plain text becomes
# {"message": "..."} with the same fields.
#
# What a request line never carries:
#   * parameters, of any kind. Not filtered ones: none. Coordinates, emails,
#     passwords, tokens and prompts all arrive as parameters.
#   * the query string: only the path is logged;
#   * secrets that are part of the path (a signed file id, a reset token): path
#     parameters that config.filter_parameters filters, and long opaque
#     segments, are replaced with [FILTERED];
#   * the client's address;
#   * a shared catch token: ShareLinkFilter takes it out of every line, whoever
#     wrote it, plain text and exception messages included;
#   * who the member is, beyond `user`: a keyed hash of their id, stable so one
#     member's requests can be followed, meaningless outside this app.
#
# Rails' own request lines ("Started GET ... for <ip>", "Processing by ...",
# "Parameters: {...}", "Completed 200 OK", "Rendered ...") are replaced by the
# single request line; `install!` detaches them.
#
# Loaded directly by config/environments/production.rb (LOG_FORMAT=plain there
# goes back to Rails' plain tagged lines), so it must not depend on the app.
module StructuredLog
  FILTERED = '[FILTERED]'
  REQUEST_ID_KEY = :structured_log_request_id
  # A path segment this long that is not a plain slug is a signed id or token.
  OPAQUE_SEGMENT_LENGTH = 40
  SLUG = /\A[a-z0-9-]+\z/
  HEX_RUN = /\h{32,}/
  USER_REF_LENGTH = 12
  MAX_MESSAGE = 10_000
  # Values with no text to check for a share token.
  AS_IS = [Numeric, Symbol, Time, Date, TrueClass, FalseClass, NilClass].freeze

  # Turns each log call into one JSON line.
  class Formatter < ::Logger::Formatter
    def call(severity, time, _progname, message)
      entry = { time: time.utc.iso8601(3), level: severity }.merge(StructuredLog.context)
      if message.is_a?(Hash)
        entry.merge!(message)
      else
        entry[:message] = StructuredLog.text(message)
      end
      "#{JSON.generate(StructuredLog.without_share_links(entry))}\n"
    rescue StandardError => e
      # A log line must never raise into the code that wrote it.
      %({"level":"ERROR","message":"unloggable entry: #{e.class}"}\n)
    end
  end

  # Replaces Rails::Rack::Logger: remembers the request id for every line the
  # request writes, and logs the start of a request without its query string or
  # the client's address.
  class RequestLogger < ::Rails::Rack::Logger
    def call(env)
      previous = ActiveSupport::IsolatedExecutionState[REQUEST_ID_KEY]
      ActiveSupport::IsolatedExecutionState[REQUEST_ID_KEY] = env['action_dispatch.request_id']
      super
    ensure
      ActiveSupport::IsolatedExecutionState[REQUEST_ID_KEY] = previous
    end

    private

    def started_request_message(request)
      StructuredLog.started_entry(request)
    end
  end

  # One line per finished controller action.
  class RequestSubscriber < ActiveSupport::LogSubscriber
    def process_action(event)
      info(StructuredLog.request_entry(event))
    end
  end

  class << self
    # The logger production writes to.
    def logger(io)
      ActiveSupport::Logger.new(io).tap { |log| log.formatter = Formatter.new }
    end

    # Fields added to every line.
    def context
      fields = { env: environment, revision: revision }
      request_id = ActiveSupport::IsolatedExecutionState[REQUEST_ID_KEY]
      fields[:request_id] = request_id if request_id
      job = ActiveSupport::ExecutionContext.to_h[:job]
      return fields unless job.respond_to?(:job_id)

      fields.merge(job: job.class.name, job_id: job.job_id)
    end

    def started_entry(request)
      { event: 'request_started', method: request.raw_request_method, path: scrub_path(request.path) }
    end

    def request_entry(event)
      payload = event.payload
      {
        event: 'request', method: payload[:method], path: request_path(payload),
        route: "#{payload[:params]&.dig('controller') || payload[:controller]}##{payload[:action]}",
        format: payload[:format].to_s, status: status_of(payload), **timings(event),
        user: payload[:user_ref], error: payload[:exception]&.first
      }.compact
    end

    def timings(event)
      { duration_ms: event.duration.round(1), db_ms: event.payload[:db_runtime]&.round(1),
        view_ms: event.payload[:view_runtime]&.round(1) }
    end

    # The path without its query string, with secret path parameters and
    # opaque segments replaced.
    def scrub_path(path, path_parameters = {})
      path = path.to_s.split('?').first.to_s
      secret_values(path_parameters).each { |value| path = path.gsub(value, FILTERED) }
      path.split('/', -1).map { |segment| opaque?(segment) ? FILTERED : segment }.join('/')
    end

    # A stable, keyed hash of a member's id: the same member always gets the
    # same reference, and it cannot be turned back into an id without the
    # app's secret.
    def user_ref(user_id)
      return if user_id.blank?

      "u_#{OpenSSL::HMAC.hexdigest('SHA256', user_ref_key, user_id.to_s)[0, USER_REF_LENGTH]}"
    end

    def text(message)
      string = message.is_a?(String) ? message : message.inspect
      string = string.dup.force_encoding(Encoding::UTF_8).scrub('?')
      string.length > MAX_MESSAGE ? "#{string[0, MAX_MESSAGE]}..." : string
    end

    # The entry with every shared catch token replaced. Filtered here and not in
    # the finished line, where the patterns would take quotes and braces too. An
    # object is checked as the text JSON.generate writes for it.
    def without_share_links(entry)
      entry.transform_values do |field|
        ShareLinkFilter.deep(field, FILTERED) do |value|
          AS_IS.any? { |type| value.is_a?(type) } ? value : ShareLinkFilter.text(value.to_s, FILTERED)
        end
      end
    end

    # Swaps Rails' prose request lines for the JSON one. Called once at boot.
    def install!
      require 'action_controller/log_subscriber'
      require 'action_view/log_subscriber'
      ActionController::LogSubscriber.detach_from(:action_controller)
      ActionView::LogSubscriber.detach_from(:action_view)
      RequestSubscriber.attach_to(:action_controller)
    end

    private

    def request_path(payload)
      request = payload[:request]
      raw = request ? request.path : payload[:path]
      scrub_path(raw, request ? request.path_parameters : {})
    end

    # An action that raised has no status of its own: it gets the one Rails
    # will answer with. One that neither finished nor raised was halted by the
    # sign-in check (Warden throws); 401 is what Devise tells Rails' own log
    # line to say for it, whatever the failure app then answers.
    def status_of(payload)
      return payload[:status] if payload[:status]
      return 401 unless payload[:exception]

      ActionDispatch::ExceptionWrapper.status_code_for_exception(payload[:exception].first)
    end

    def secret_values(path_parameters)
      values = path_parameters.to_h.except(:controller, :action, :format).transform_values(&:to_s)
      filtered = parameter_filter.filter(values)
      values.select { |key, value| value.present? && filtered[key] != value }.values
    end

    def opaque?(segment)
      return true if segment.match?(HEX_RUN)

      segment.length > OPAQUE_SEGMENT_LENGTH && !segment.match?(SLUG)
    end

    def parameter_filter
      @parameter_filter ||= ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    end

    def user_ref_key
      @user_ref_key ||= Rails.application.key_generator.generate_key('structured-log-user-ref', 32)
    end

    def environment
      @environment ||= Rails.env.to_s
    end

    # The first 12 characters of the release's commit, or "unknown".
    def revision
      @revision ||= AppRevision.current[0, 12]
    end
  end
end
