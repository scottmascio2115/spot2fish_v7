# frozen_string_literal: true

module DbIntegrity
  # Read-only preflight for the constraint migrations (unique indexes, foreign
  # keys, NOT NULLs on the join tables). For every proposed constraint it
  # counts the existing rows that would make the migration fail. It never
  # writes: every query runs inside a transaction that is switched to READ ONLY
  # and then rolled back.
  #
  # Run it against production BEFORE the migrations: `rake db_integrity:preflight`.
  # Keep CHECKS in step with the migrations — one entry per constraint.
  class Preflight
    Check = Struct.new(:kind, :label, :count_sql, :inspect_sql)
    Result = Struct.new(:check, :violations) do
      def ok? = violations.zero?
    end

    # [table, columns] — a unique index is proposed on each.
    UNIQUE = [
      ['user_spots', %w[user_id spot_id]],
      ['spot_trips', %w[trip_id spot_id]],
      ['trip_users', %w[trip_id user_id]],
      ['email_prospects', %w[email]]
    ].freeze

    # [child table, column, parent table] — a foreign key is proposed on each.
    FOREIGN_KEYS = [
      %w[spot_trips spot_id spots],
      %w[spot_trips trip_id trips],
      %w[trip_users trip_id trips],
      %w[trip_users user_id users]
    ].freeze

    # [table, column] — NOT NULL is proposed on each.
    NOT_NULL = [
      %w[spot_trips spot_id],
      %w[spot_trips trip_id],
      %w[trip_users trip_id],
      %w[trip_users user_id],
      %w[trip_emails trip_id],
      %w[email_prospects email]
    ].freeze

    TABLES = (UNIQUE.map(&:first) + FOREIGN_KEYS.map(&:first) + NOT_NULL.map(&:first)).uniq.freeze

    def self.checks
      UNIQUE.map { |table, columns| unique_check(table, columns) } +
        FOREIGN_KEYS.map { |child, column, parent| foreign_key_check(child, column, parent) } +
        NOT_NULL.map { |table, column| not_null_check(table, column) }
    end

    # Violations = rows that would have to go (or change) for the index to
    # build: every row of a duplicate group beyond the first. Rows with a NULL
    # key are left to the NOT NULL checks (a unique index ignores them).
    def self.unique_check(table, columns)
      list = columns.join(', ')
      present = columns.map { |column| "#{column} IS NOT NULL" }.join(' AND ')
      groups = "SELECT #{list}, COUNT(*) AS copies FROM #{table} WHERE #{present} GROUP BY #{list} HAVING COUNT(*) > 1"
      Check.new(:unique, "#{table} (#{list})",
                "SELECT COALESCE(SUM(copies - 1), 0) FROM (#{groups}) AS duplicate_groups",
                "#{groups} ORDER BY copies DESC")
    end

    def self.foreign_key_check(child, column, parent)
      orphans = "FROM #{child} WHERE #{column} IS NOT NULL " \
                "AND NOT EXISTS (SELECT 1 FROM #{parent} WHERE #{parent}.id = #{child}.#{column})"
      Check.new(:foreign_key, "#{child}.#{column} -> #{parent}.id",
                "SELECT COUNT(*) #{orphans}", "SELECT * #{orphans}")
    end

    def self.not_null_check(table, column)
      nulls = "FROM #{table} WHERE #{column} IS NULL"
      Check.new(:not_null, "#{table}.#{column}", "SELECT COUNT(*) #{nulls}", "SELECT * #{nulls}")
    end

    attr_reader :results, :table_sizes

    def initialize(connection: ActiveRecord::Base.connection)
      @connection = connection
    end

    def run
      read_only do
        @table_sizes = TABLES.index_with { |table| count("SELECT COUNT(*) FROM #{table}") }
        @results = self.class.checks.map { |check| Result.new(check, count(check.count_sql)) }
      end
      self
    end

    def failures
      results.reject(&:ok?)
    end

    def clean?
      failures.empty?
    end

    def report
      [header, *results.map { |result| line(result) }, '', summary].join("\n")
    end

    private

    # READ ONLY makes Postgres itself refuse any write, and the rollback
    # restores the session (it is a savepoint when a transaction is already
    # open, as in the test suite).
    def read_only
      @connection.transaction(requires_new: true) do
        @connection.execute('SET LOCAL transaction_read_only = on')
        yield
        raise ActiveRecord::Rollback
      end
    end

    def count(sql)
      @connection.select_value(sql).to_i
    end

    def header
      sizes = table_sizes.map { |table, rows| "#{table}=#{rows}" }.join('  ')
      "db_integrity:preflight (read-only, nothing is modified)\nTable rows: #{sizes}\n"
    end

    def line(result)
      status = result.ok? ? '[ ok ]' : '[FAIL]'
      text = format('%<status>s %<kind>-11s %<label>-34s %<count>d violating row(s)',
                    status: status, kind: result.check.kind, label: result.check.label, count: result.violations)
      result.ok? ? text : "#{text}\n         inspect: #{result.check.inspect_sql};"
    end

    def summary
      return "All #{results.size} checks passed: the constraint migrations are safe to run." if clean?

      "#{failures.size} of #{results.size} checks FAILED. Do not run the constraint migrations until all pass."
    end
  end
end
