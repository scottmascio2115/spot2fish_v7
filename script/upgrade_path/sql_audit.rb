# frozen_string_literal: true

# Reads the SQL the pending migrations really executed and fails on any
# statement that is unsafe against a table that is serving traffic. For
# bin/ci-upgrade-path; standard library only.
#
#   ruby script/upgrade_path/sql_audit.rb <release.log> <deployed schema.rb>
#
# The log is the output of the Procfile's release command run with
# RAILS_LOG_LEVEL=debug, so it is what Postgres was actually sent: helper
# methods, `if_not_exists` branches and loops are already resolved, which a
# reading of the migration source cannot do. A table is "live" when it exists
# in the deployed schema; tables the release itself creates are exempt.
#
# UNSAFE (the check fails):
#   * building or dropping an index without CONCURRENTLY (blocks writes for
#     the whole build);
#   * adding a foreign key or check constraint without NOT VALID (scans the
#     table under a lock that blocks writes), or validating one inside the
#     transaction that added it (the lock is then held through the scan);
#   * SET NOT NULL without a validated check constraint on that column first
#     (a full scan under ACCESS EXCLUSIVE, which blocks reads too);
#   * adding a NOT NULL column without a default (fails on a table with rows)
#     or a column with a computed default (rewrites the table);
#   * changing a column's type, renaming or dropping a column or table,
#     adding a primary key or unique constraint directly, TRUNCATE (but for
#     the one documented drop of a table no code uses any more, DROPPED, which
#     is only a brief exclusive lock);
#   * writing to a live table other than the ones whose clean-up is documented
#     and verified row by row by verify_data.rb, or a clean-up DELETE with no
#     LIMIT (one unbounded statement holding its row locks until it ends);
#   * on a table a migration is documented to rewrite values in (REWRITTEN),
#     anything but an UPDATE of exactly those columns, or one with no LIMIT.
#
#   * a statement that needs a brief exclusive lock and runs with no
#     lock_timeout. It is instant once it has the lock, but while it waits
#     behind a long-running query every other query on that table queues
#     behind it. (Reported per migration as a "note"; any note fails.)

require 'json'

module UpgradePath
  class SqlAudit
    Statement = Struct.new(:sql, :in_transaction, :lock_timeout, keyword_init: true)
    Migration = Struct.new(:version, :name, :statements, :unsafe, :notes, keyword_init: true)

    # Tables whose rows the constraint migrations are documented to delete or merge.
    CLEANED_UP = %w[user_spots spot_trips trip_users email_prospects].freeze
    # Tables whose rows a migration is documented to rewrite in place, with the
    # only columns it may set (NormalizeLegacySpotStateCodes). verify_data.rb
    # checks the values row by row.
    REWRITTEN = { 'spots' => %w[state updated_at] }.freeze
    # Tables a contract-step migration is documented to drop, after the code
    # stopped using them (I-043: S2F-072 stopped all use, S2F-074 drops it;
    # Scott approved deleting its rows 2026-12-17). Add a table here only with
    # that approval.
    DROPPED = %w[trip_emails].freeze
    BOOKKEEPING = %w[schema_migrations ar_internal_metadata].freeze
    STATEMENT = /\A\s+(?:[A-Z][\w:]*(?: [A-Z][\w:]*)* )?\((\d+(?:\.\d+)?)ms\)\s+(.*)\z/
    VERBS = %w[SELECT INSERT UPDATE DELETE WITH CREATE ALTER DROP TRUNCATE BEGIN COMMIT ROLLBACK SET RESET LOCK].freeze
    KEYWORDS = /\A(?:#{VERBS.join('|')})\b/i
    TABLE_VERBS = ['ALTER TABLE(?: IF EXISTS)?(?: ONLY)?', 'DELETE FROM', 'UPDATE', 'INSERT INTO',
                   'TRUNCATE(?: TABLE)?', 'DROP TABLE(?: IF EXISTS)?', 'LOCK TABLE'].freeze
    TABLE_STATEMENT = /\A(?:#{TABLE_VERBS.join('|')}) (\w+)/i
    # What one migration has done so far: tables with a validated check
    # constraint (for SET NOT NULL), constraints added in the open transaction.
    Seen = Struct.new(:validated_checks, :added_in_transaction)

    def initialize(log, live_tables)
      @lines = log.lines(chomp: true).map { |line| self.class.plain(line).gsub(/\e\[[0-9;]*m/, '') }
      @live = live_tables
      @migrations = []
    end

    # Production logs each line as a JSON object (lib/structured_log.rb); the
    # SQL is its "message". Anything else (the migration banners, a plain log
    # with LOG_FORMAT=plain) is already the text.
    def self.plain(line)
      return line unless line.start_with?('{"time":')

      JSON.parse(line).fetch('message', '').to_s
    rescue JSON::ParserError
      line
    end

    def self.live_tables(schema_source)
      schema_source.scan(/^\s*create_table "(\w+)"/).flatten
    end

    def run
      parse
      @migrations.each { |migration| audit(migration) }
      self
    end

    attr_reader :migrations

    def unsafe? = @migrations.any? { |migration| migration.unsafe.any? }

    # A brief exclusive lock taken with no lock_timeout, in any migration.
    def unguarded_locks? = @migrations.any? { |migration| migration.notes.any? }

    def report
      lines = @migrations.flat_map do |migration|
        verdict = migration.unsafe.any? ? 'UNSAFE' : 'ok'
        ["#{verdict.ljust(6)} #{migration.version} #{migration.name} (#{migration.statements.size} statements)"] +
          migration.unsafe.map { |text| "         UNSAFE: #{text}" } + migration.notes.map do |text|
                                                                         "         note: #{text}"
                                                                       end
      end
      lines.join("\n")
    end

    private

    # ---- reading the log -----------------------------------------------------

    def parse
      current = nil
      in_transaction = false
      lock_timeout = nil # nil, :session or :local
      @lines.each do |line|
        if (match = line.match(/\A== (\d+) (\w+): migrating/))
          current = Migration.new(version: match[1], name: match[2], statements: [], unsafe: [], notes: [])
          @migrations << current
        elsif line.match?(/\A== \d+ \w+: migrated/)
          current = nil
        elsif (match = line.match(STATEMENT)) && match[2].match?(KEYWORDS)
          sql = match[2].delete('"').squeeze(' ').strip
          case sql
          when /\ABEGIN\b/i then in_transaction = true
          when /\A(COMMIT|ROLLBACK)\b/i
            in_transaction = false
            lock_timeout = nil if lock_timeout == :local
          when /\ASET LOCAL lock_timeout\b/i then lock_timeout = :local
          when /\ASET lock_timeout\b/i then lock_timeout = (sql.match?(/=\s*'?0'?\s*\z/) ? nil : :session)
          when /\ARESET lock_timeout\b/i then lock_timeout = nil
          else
            current&.statements&.push(Statement.new(sql:, in_transaction:, lock_timeout: !lock_timeout.nil?))
          end
        end
      end
    end

    # ---- judging it ----------------------------------------------------------

    def audit(migration)
      seen = Seen.new([], [])
      migration.statements.each do |statement|
        sql = statement.sql
        table = target(sql)
        next unless table && @live.include?(table)

        seen.added_in_transaction.clear unless statement.in_transaction
        judge(migration, statement, table, seen)
      end
      migration.unsafe.uniq!
      migration.notes.uniq!
    end

    def target(sql)
      sql[TABLE_STATEMENT, 1] ||
        sql[/\ACREATE (?:UNIQUE )?INDEX .*? ON (?:ONLY )?(\w+)/i, 1] ||
        (sql.match?(/\ADROP INDEX/i) ? index_table(sql) : nil) ||
        (sql.match?(/\AWITH\b/i) ? sql[/\)\s*(?:DELETE FROM|UPDATE) (\w+)/i, 1] : nil)
    end

    # DROP INDEX names no table; Rails' index names carry it.
    def index_table(sql)
      name = sql[/\ADROP INDEX (?:CONCURRENTLY )?(?:IF EXISTS )?(\w+)/i, 1].to_s
      @live.select { |table| name.start_with?("index_#{table}_on_") }.max_by(&:size)
    end

    def judge(migration, statement, table, seen)
      sql = statement.sql
      unsafe = ->(text) { migration.unsafe << "#{text}: #{sql[0, 160]}" }
      case sql
      when /\ACREATE (UNIQUE )?INDEX/i
        unsafe['index built without CONCURRENTLY'] unless sql.match?(/INDEX CONCURRENTLY/i)
      when /\ADROP INDEX/i
        unsafe['index dropped without CONCURRENTLY'] unless sql.match?(/INDEX CONCURRENTLY/i)
      when /\ADROP TABLE (?:IF EXISTS )?(\w+)\s*\z/i
        judge_drop(migration, statement, Regexp.last_match(1), unsafe)
      when /\A(TRUNCATE|DROP TABLE|LOCK TABLE)/i
        unsafe["#{Regexp.last_match(1).downcase} on a live table"]
      when /\A(DELETE FROM|UPDATE|INSERT INTO|WITH)\b/i
        judge_write(sql, table, unsafe)
      when /\AALTER TABLE/i
        judge_alter(migration, statement, table, seen, unsafe)
      end
    end

    # A documented drop (DROPPED) is a brief ACCESS EXCLUSIVE lock, so it must
    # run under a lock_timeout; a drop of any other table loses live rows.
    def judge_drop(migration, statement, table, unsafe)
      return unsafe['drop table on a live table'] unless DROPPED.include?(table)
      return if statement.lock_timeout

      migration.notes << "brief exclusive lock on #{table} taken with no lock_timeout: #{statement.sql[0, 110]}"
    end

    def judge_write(sql, table, unsafe)
      return if BOOKKEEPING.include?(table)
      return judge_rewrite(sql, table, unsafe) if REWRITTEN.key?(table)
      unless CLEANED_UP.include?(table)
        return unsafe["writes to live table #{table}, whose rows no migration is documented to change"]
      end

      unsafe["unbatched clean-up of #{table} (no LIMIT)"] unless sql.match?(/\bLIMIT \d+/i)
    end

    def judge_rewrite(sql, table, unsafe)
      assignments = sql[/\AUPDATE #{table} SET (.+?) (?:FROM|WHERE)\b/i, 1]
      return unsafe["writes to live table #{table} other than the documented UPDATE"] unless assignments

      columns = assignments.split(',').map { |assignment| assignment[/\A\s*(\w+)\s*=/, 1].to_s }
      extra = columns - REWRITTEN.fetch(table)
      unsafe["rewrites #{table} column(s) no migration is documented to change (#{extra.join(', ')})"] if extra.any?
      unsafe["unbatched rewrite of #{table} (no LIMIT)"] unless sql.match?(/\bLIMIT \d+/i)
    end

    def judge_alter(migration, statement, table, seen, unsafe)
      sql = statement.sql
      case sql
      when /VALIDATE CONSTRAINT (\w+)/i
        name = Regexp.last_match(1)
        unsafe['constraint validated inside the transaction that added it'] if seen.added_in_transaction.include?(name)
        seen.validated_checks << table
        return # SHARE UPDATE EXCLUSIVE: blocks neither reads nor writes
      when /ADD CONSTRAINT (\w+) (FOREIGN KEY|CHECK)/i
        seen.added_in_transaction << Regexp.last_match(1) if statement.in_transaction
        unsafe["#{Regexp.last_match(2).downcase} added without NOT VALID"] unless sql.match?(/NOT VALID/i)
      when /ADD (CONSTRAINT \w+ )?(PRIMARY KEY|UNIQUE)/i
        unsafe["#{Regexp.last_match(2).downcase} constraint added directly (builds its index under an exclusive lock)"]
      when /ALTER (COLUMN )?\w+ SET NOT NULL/i
        unsafe['SET NOT NULL with no validated check constraint before it'] unless seen.validated_checks.include?(table)
      when /ALTER (COLUMN )?\w+ (SET DATA )?TYPE/i then unsafe['column type changed']
      when /\bRENAME\b/i then unsafe['rename on a live table']
      when /DROP (COLUMN )?(?!CONSTRAINT|NOT NULL|DEFAULT)\w+/i then unsafe['column dropped']
      when /ADD (COLUMN )?(?!CONSTRAINT)\w+/i then judge_add_column(sql, unsafe)
      end
      return if statement.lock_timeout

      migration.notes << "brief exclusive lock on #{table} taken with no lock_timeout: #{sql[0, 110]}"
    end

    def judge_add_column(sql, unsafe)
      default = sql[/\bDEFAULT (.+?)(?: NOT NULL| NULL|\z)/i, 1]
      unsafe['NOT NULL column added without a default'] if sql.match?(/NOT NULL/i) && default.nil?
      unsafe['column added with a computed default (rewrites the table)'] if default&.match?(/\w\s*\(/)
    end
  end
end

if $PROGRAM_NAME == __FILE__
  log, schema = ARGV
  abort 'usage: sql_audit.rb <release.log> <deployed schema.rb>' unless schema
  audit = UpgradePath::SqlAudit.new(File.read(log), UpgradePath::SqlAudit.live_tables(File.read(schema))).run
  puts audit.report
  abort 'FAILED: no migration found in the release log' if audit.migrations.empty?
  silent = audit.migrations.select { |migration| migration.statements.empty? }
  # Every migration sends at least one statement; none in the log means the SQL
  # was not captured and this audit saw nothing.
  abort "FAILED: no SQL captured for #{silent.map(&:name).join(', ')} (is RAILS_LOG_LEVEL=debug set?)" if silent.any?
  abort 'FAILED: a migration runs a statement that is unsafe on a live table' if audit.unsafe?
  if audit.unguarded_locks?
    abort 'FAILED: a migration takes an exclusive lock on a live table with no lock_timeout ' \
          '(see the notes above; DbIntegrity::SafeConstraints#with_lock_retries)'
  end
  puts "ok: #{audit.migrations.size} migrations, #{audit.migrations.sum do |m|
    m.statements.size
  end} statements, none unsafe on a live table"
end
