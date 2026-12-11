# frozen_string_literal: true

# Counts the SQL statements a block really sends to the database (schema
# lookups, transaction bookkeeping and query-cache hits excluded).
#
# Query-growth regression specs render a page at N records and again at 2N and
# assert the count stays flat. That catches the N+1 shapes prosopite cannot
# fingerprint (`exists?`, per-record predicates, a lookup repeated once per
# distinct parent) as well as the ones it can.
module QueryCounter
  IGNORED_SQL = /\A\s*(BEGIN|COMMIT|ROLLBACK|SAVEPOINT|RELEASE SAVEPOINT)/i

  def sql_queries(&)
    queries = []
    callback = lambda do |_name, _start, _finish, _id, payload|
      next if payload[:cached] || payload[:name] == 'SCHEMA' || payload[:sql].match?(IGNORED_SQL)

      queries << payload[:sql]
    end
    ActiveSupport::Notifications.subscribed(callback, 'sql.active_record', &)
    queries
  end

  def count_queries(&)
    sql_queries(&).size
  end

  # Calls `grow` (adds one batch of records), renders the page, then grows and
  # renders again: the second render must not need more queries than the
  # first. The untimed first render absorbs one-off costs. Returns the two
  # response bodies so the caller can prove the page really did get bigger.
  def expect_flat_query_count(grow:, &request)
    grow.call
    request.call
    before = count_queries(&request)
    small_page = response.body
    grow.call
    after = count_queries(&request)

    expect(after).to be <= before,
                     "queries grew with the data: #{before} at N, #{after} at 2N"
    [small_page, response.body]
  end
end

RSpec.configure do |config|
  config.include QueryCounter, type: :request
end
