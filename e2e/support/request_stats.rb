# frozen_string_literal: true

# Loaded only by the end-to-end boot (config/environments/test.rb, under
# E2E_REAL_BACKENDS=1), never in production or by RSpec.
#
# Adds one response header, `X-E2E-Queries`: how many SQL statements the
# request ran (cached lookups, schema reflection and transaction markers
# excluded), so e2e/gates/performance.spec.ts can hold each key page to a query
# budget measured on the real boot. Rack::Runtime already reports the server
# time as `X-Runtime`.
#
# The count is per thread: Puma serves requests concurrently, and Solid Queue
# runs jobs in the same process, so a process-wide counter would mix them.
class E2eRequestStats
  COUNTER = :e2e_request_stats_queries
  IGNORED = %w[SCHEMA TRANSACTION].freeze

  def self.subscribe
    @subscribe ||= ActiveSupport::Notifications.subscribe('sql.active_record') do |*, payload|
      next if Thread.current[COUNTER].nil? || payload[:cached] || IGNORED.include?(payload[:name])

      Thread.current[COUNTER] += 1
    end
  end

  def initialize(app)
    @app = app
    self.class.subscribe
  end

  def call(env)
    Thread.current[COUNTER] = 0
    status, headers, body = @app.call(env)
    headers['x-e2e-queries'] = Thread.current[COUNTER].to_s
    [status, headers, body]
  ensure
    Thread.current[COUNTER] = nil
  end
end
