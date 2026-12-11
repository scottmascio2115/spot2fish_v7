# frozen_string_literal: true

# Counts the SQL statements a block sends (schema lookups and transaction
# bookkeeping excluded).
#
# Query-growth regression specs render a page at N records and again at 2N and
# assert the count stays flat. That catches the N+1 shapes prosopite cannot
# fingerprint (`exists?`, per-record predicates, a lookup repeated once per
# distinct parent) as well as the ones it can.
module QueryCounter
  IGNORED_SQL = /\A\s*(BEGIN|COMMIT|ROLLBACK|SAVEPOINT|RELEASE SAVEPOINT)/i

  # The statements the block really sends to the database. Pass `cached: true`
  # to also list the ones Rails' per-request query cache answered, i.e. every
  # statement the code asked for.
  def sql_queries(cached: false, &)
    queries = []
    callback = lambda do |_name, _start, _finish, _id, payload|
      next if payload[:name] == 'SCHEMA' || payload[:sql].match?(IGNORED_SQL)
      next if payload[:cached] && !cached

      queries << payload[:sql]
    end
    ActiveSupport::Notifications.subscribed(callback, 'sql.active_record', &)
    queries
  end

  def count_queries(...)
    sql_queries(...).size
  end

  # Calls `grow` (adds one batch of records), renders the page, then grows and
  # renders again: the second render must not ask for more statements than the
  # first. The untimed first render absorbs one-off costs. Returns the two
  # response bodies so the caller can prove the page really did get bigger.
  #
  # Query-cache hits are counted too, on purpose. Whether a repeated preload is
  # a cache hit depends on its bind values matching exactly, including the
  # order of an `IN (...)` list, and that order follows the row order of
  # whichever unordered SELECT fed it. Two lists that load the same parents
  # (the feed's catches and its trophies' catches both preload spots and
  # photos) therefore hit the cache only when Postgres happens to return both
  # in the same physical order, so the count of statements that reach the
  # database wobbles by a constant from run to run. The count of statements
  # asked for does not, and a per-record lookup still raises it.
  def expect_flat_query_count(grow:, &request)
    grow.call
    request.call
    before = count_queries(cached: true, &request)
    small_page = response.body
    grow.call
    after = count_queries(cached: true, &request)

    expect(after).to be <= before,
                     "statements asked for grew with the data: #{before} at N, #{after} at 2N"
    [small_page, response.body]
  end
end

RSpec.configure do |config|
  config.include QueryCounter, type: :request
end
