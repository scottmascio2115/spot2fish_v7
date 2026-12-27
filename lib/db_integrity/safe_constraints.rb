# frozen_string_literal: true

module DbIntegrity
  # Mixed into the constraint migrations so they can run unattended on a live
  # database that still holds the rows the constraints forbid. Each helper
  # first removes the violating rows, then adds the constraint, and is safe to
  # run again after a failure part-way through.
  #
  # Two helpers are for any migration, with no rows involved:
  # `build_lookup_index` (a plain index that rebuilds an INVALID leftover) and
  # `with_lock_retries` (short DDL that gives up and retries instead of
  # queueing traffic behind it).
  #
  # What gets deleted (the migrations log a count per step, never row data):
  #   * rows with a NULL in a column that becomes NOT NULL
  #   * rows whose foreign key points at a parent row that no longer exists
  #   * every copy of a duplicate key beyond the one the keep rule selects
  #
  # Requirements on the including migration: `disable_ddl_transaction!` (the
  # index builds are concurrent, and each delete batch must commit on its own
  # so no lock is held across batches).
  #
  # Table and column names are interpolated into SQL. They are constants
  # written in the migrations, never user input.
  module SafeConstraints # rubocop:disable Metrics/ModuleLength -- the migration-safety helpers share their private steps; size only, no split idea filed yet
    BATCH_SIZE = 5_000
    # A concurrent unique build fails if a duplicate is inserted between the
    # dedupe and the end of the build; clean up and try again this many times.
    INDEX_ATTEMPTS = 5
    # Short DDL waits at most this long for its lock, so a long-running
    # transaction cannot make it queue every other query on the table behind
    # it. It is retried rather than left waiting.
    LOCK_TIMEOUT = '5s'
    LOCK_ATTEMPTS = 20
    LOCK_RETRY_SLEEP = 1

    # NOT NULL without a long ACCESS EXCLUSIVE scan and without a window in
    # which new NULLs can arrive: a NOT VALID check constraint stops new NULLs
    # first, then the existing ones are deleted, the check is validated (a scan
    # under a lock that does not block writes), and SET NOT NULL reuses the
    # validated check instead of scanning again.
    def enforce_not_null(table, column, key: 'ctid')
      check = "#{table}_#{column}_not_null"
      unless column_not_null?(table, column)
        unless check_constraint_present?(table, check)
          with_lock_retries { add_check_constraint table, "#{column} IS NOT NULL", name: check, validate: false }
        end
        delete_in_batches(table, "with a NULL #{column}", key:, where: "#{column} IS NULL")
        with_lock_retries { validate_check_constraint table, name: check }
        with_lock_retries { change_column_null table, column, false }
      end
      with_lock_retries { remove_check_constraint table, name: check } if check_constraint_present?(table, check)
    end

    # The key goes on NOT VALID first, so from that moment no new orphan can be
    # written; then the existing orphans are deleted and the key is validated.
    # NULLs are not orphans (a foreign key ignores them).
    def enforce_foreign_key(table, parent, column:, on_delete:, key: 'ctid')
      unless foreign_key_exists?(table, parent, column:)
        with_lock_retries { add_foreign_key table, parent, column:, on_delete:, validate: false }
      end
      orphaned = "#{column} IS NOT NULL AND " \
                 "NOT EXISTS (SELECT 1 FROM #{parent} WHERE #{parent}.id = #{table}.#{column})"
      delete_in_batches(table, "pointing at a missing #{parent} row (#{column})", key:, where: orphaned)
      with_lock_retries { validate_foreign_key table, parent, column: }
    end

    # Builds a unique index concurrently. The block removes the duplicates; it
    # runs before every attempt. An INVALID index of the same name (left by an
    # earlier failed concurrent build) is dropped and rebuilt, because
    # `IF NOT EXISTS` would otherwise skip it and leave nothing enforcing
    # uniqueness.
    def build_unique_index(table, columns, name:) # rubocop:disable Metrics/MethodLength -- the retry must wrap the invalid-index drop, the cleanup block and the build together
      attempts = 0
      begin
        attempts += 1
        drop_invalid_index(table, name)
        return if index_valid?(name)

        yield
        add_index table, columns, unique: true, name:, algorithm: :concurrently, if_not_exists: true
      rescue ActiveRecord::RecordNotUnique
        raise if attempts >= INDEX_ATTEMPTS

        say "#{table}: a duplicate arrived during the index build, cleaning up and retrying"
        retry
      end
    end

    # Builds a plain (non-unique) index concurrently. An INVALID index of the
    # same name, left by a concurrent build that was interrupted (a cancelled
    # release, a deadlock, a lock timeout), is dropped and rebuilt first:
    # `IF NOT EXISTS` alone accepts it, the migration is recorded as run, and
    # Postgres never reads an invalid index, so the lookup it was added for
    # stays a full scan with nothing saying so.
    def build_lookup_index(table, columns, name: index_name(table, column: columns))
      unless table_exists?(table)
        return say("#{table}: table is gone (dropped by a later migration), no index to build")
      end

      drop_invalid_index(table, name)
      add_index table, columns, name:, algorithm: :concurrently, if_not_exists: true
    end

    # Keeps one row per key and deletes the rest. `key` identifies a row: the
    # primary key where there is one, otherwise ctid (the physical row address,
    # which works on a table without an id). The lowest `key` in each group is
    # kept. Rows with a NULL in the key are skipped (a unique index ignores
    # them).
    def delete_duplicates(table, columns, key: 'ctid')
      list = columns.join(', ')
      present = columns.map { |column| "#{column} IS NOT NULL" }.join(' AND ')
      ranked = "SELECT #{key} AS row_key, ROW_NUMBER() OVER (PARTITION BY #{list} ORDER BY #{key}) AS copy " \
               "FROM #{table} WHERE #{present}"
      surplus = "SELECT row_key FROM (#{ranked}) ranked WHERE copy > 1"
      delete_in_batches(table, "duplicating (#{list})", key:, select: surplus)
    end

    # Deletes matching rows a batch per statement. Outside a DDL transaction
    # each batch commits on its own, so row locks are held only briefly.
    # Logs the number of rows removed, nothing about their contents.
    def delete_in_batches(table, description, key:, where: nil, select: nil)
      select ||= "SELECT #{key} FROM #{table} WHERE #{where}"
      delete = "DELETE FROM #{table} WHERE #{key} = ANY (ARRAY(#{select} LIMIT #{BATCH_SIZE}))"
      removed = 0
      loop do
        batch = exec_delete(delete)
        removed += batch
        break if batch < BATCH_SIZE
      end
      say "#{table}: removed #{removed} row(s) #{description}"
      removed
    end

    def drop_invalid_index(table, name)
      return if index_valid?(name)
      return unless catalog_match?("SELECT 1 FROM pg_index WHERE indexrelid = #{regclass(name)}")

      say "#{table}: dropping INVALID index #{name} left by a failed build"
      remove_index table, name:, algorithm: :concurrently
    end

    def index_valid?(name)
      catalog_match?("SELECT 1 FROM pg_index WHERE indexrelid = #{regclass(name)} AND indisvalid AND indisready")
    end

    def column_not_null?(table, column)
      catalog_match?("SELECT 1 FROM pg_attribute WHERE attrelid = #{regclass(table)} " \
                     "AND attname = #{connection.quote(column.to_s)} AND attnotnull AND NOT attisdropped")
    end

    def check_constraint_present?(table, name)
      catalog_match?("SELECT 1 FROM pg_constraint WHERE conrelid = #{regclass(table)} " \
                     "AND conname = #{connection.quote(name)} AND contype = 'c'")
    end

    # Read from the catalog (not the schema cache), resolving names through
    # the search path like every other statement here.
    def catalog_match?(sql)
      connection.select_value(sql).present?
    end

    def regclass(name)
      "to_regclass(#{connection.quote(name.to_s)})"
    end

    # Runs short DDL with a lock timeout, retrying when the lock is busy.
    def with_lock_retries(&)
      attempts = 0
      begin
        attempts += 1
        with_lock_timeout(&)
      rescue ActiveRecord::LockWaitTimeout
        raise if attempts >= LOCK_ATTEMPTS

        sleep LOCK_RETRY_SLEEP
        retry
      end
    end

    def with_lock_timeout
      connection.execute "SET lock_timeout = '#{LOCK_TIMEOUT}'"
      yield
    ensure
      connection.execute 'RESET lock_timeout'
    end
  end
end
