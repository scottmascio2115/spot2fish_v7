# frozen_string_literal: true

require 'json'
require_relative 'approved_table_drops'
require_relative 'diff'

module AgentLoop
  # Static checks on the migrations a branch adds, before they reach Heroku's
  # release phase (`rails db:migrate` runs on every deploy, and rolling the
  # code back does NOT roll the schema back). So every migration must be:
  #   * reversible (db:rollback works),
  #   * safe while the OLD code is still serving traffic (expand/contract:
  #     add things; never rename, retype or drop in the same deploy),
  #   * non-blocking on a live table (concurrent indexes, no NOT NULL without
  #     a default on existing tables).
  # Dropping or deleting data is a hard stop for Scott. The one exception is a
  # table drop he already approved, by migration file and table
  # (approved_table_drops.yml).
  #
  # The migration-guard agent pairs this with a real migrate/rollback/migrate
  # round trip on a scratch database (see .claude/agents/migration-guard.md).
  class MigrationGuard
    Finding = Struct.new(:level, :file, :rule, :message, keyword_init: true) do
      def to_h = super.transform_values { |v| v.is_a?(Symbol) ? v.to_s : v }
    end

    DELETION = [
      [/\b(drop_table|drop_join_table)\b/, 'drops a table'],
      [/\b(remove_column|remove_columns|remove_reference|remove_belongs_to|remove_timestamps)\b/, 'removes a column'],
      [/\.(delete_all|destroy_all|destroy!?)\b/, 'deletes rows'],
      [/\b(DELETE\s+FROM|TRUNCATE|DROP\s+(TABLE|COLUMN))\b/i, 'deletes data in raw SQL']
    ].freeze

    EXIT_CODES = { pass: 0, fail: 1, hard_stop: 2 }.freeze

    # existing_tables: tables in db/schema.rb on the base branch (live in prod).
    # approved_drops: ApprovedTableDrops entries as they are on the base branch.
    def initialize(diff:, existing_tables:, base_schema_version: nil, approved_drops: [])
      @diff = diff
      @existing = existing_tables
      @base_version = base_schema_version
      @approved_drops = approved_drops
    end

    def migrations = @diff.select { |f| f.path.match?(%r{\Adb/migrate/\d+_.+\.rb\z}) }

    def findings
      @findings ||= begin
        list = []
        migrations.each { |f| list.concat(check_file(f)) }
        list.concat(schema_findings)
        list
      end
    end

    def verdict
      return :hard_stop if findings.any? { |f| f.level == :hard_stop }
      return :fail if findings.any? { |f| f.level == :fail }

      :pass
    end

    def exit_code = EXIT_CODES.fetch(verdict)

    def result
      { verdict: verdict, migrations: migrations.map(&:path), findings: findings.map(&:to_h) }
    end

    def report
      return 'Migration guard: no new migrations (pass)' if migrations.empty?

      lines = ["Migration guard: #{verdict} (#{migrations.size} migration(s))"]
      findings.each { |f| lines << "  #{f.level.to_s.upcase} #{f.rule} #{f.file}: #{f.message}" }
      lines.join("\n")
    end

    # ---- CLI --------------------------------------------------------------

    def self.cli(argv, out: $stdout)
      opts = { base: 'origin/main', head: 'HEAD', json: false }
      until argv.empty?
        case (arg = argv.shift)
        when '--base' then opts[:base] = argv.shift
        when '--head' then opts[:head] = argv.shift
        when '--json' then opts[:json] = true
        else raise ArgumentError, "unknown option #{arg}"
        end
      end

      base_schema = base_file(opts[:base], 'db/schema.rb')
      tables = base_schema.scan(/create_table "(\w+)"/).flatten
      base_version = base_schema[/define\(version:\s*([\d_]+)\)/, 1]&.delete('_')&.to_i
      guard = new(diff: Diff.from_git(base: opts[:base], head: opts[:head]), existing_tables: tables,
                  base_schema_version: base_version,
                  # From the base, never the branch: a card cannot approve its own drop.
                  approved_drops: ApprovedTableDrops.parse(base_file(opts[:base], ApprovedTableDrops::PATH)))
      out.puts(opts[:json] ? JSON.pretty_generate(guard.result) : guard.report)
      guard.exit_code
    end

    def self.base_file(base, path)
      IO.popen(['git', 'show', "#{base}:#{path}"], err: File::NULL, &:read).to_s
    end
    private_class_method :base_file

    private

    def check_file(file)
      unless file.new_file?
        return [finding(:fail, file, :edited_old_migration,
                        'edits or deletes a migration that already exists on main; add a new one instead')]
      end

      src = file.added_text
      code = strip_comments(src)
      created = code.scan(/create_table\s+:?["']?(\w+)/).flatten
      list = []
      unless src.start_with?('# frozen_string_literal: true')
        list << finding(:fail, file, :frozen_string_literal,
                        'missing `# frozen_string_literal: true` (RuboCop does not lint db/migrate)')
      end
      list.concat(deletion_findings(file, code))
      list.concat(reversibility_findings(file, code))
      list.concat(live_table_findings(file, code, created))
      list.concat(constraint_findings(file, code, created))
      list.concat(backfill_findings(file, code))
      list.concat(ordering_findings(file))
      list
    end

    # `down` only runs on a rollback, where undoing an added column is the point.
    def deletion_findings(file, code)
      forward = code.sub(/def down\b.*?^\s{2}end\b/m, '')
      forward, waived = without_approved_drops(file, forward)
      waived + DELETION.filter_map do |re, what|
        finding(:hard_stop, file, :data_deletion, "#{what}: Scott decides on deleting user data") if re.match?(forward)
      end
    end

    # Takes each approved drop out of the text once, so whatever else the
    # migration deletes is still found.
    def without_approved_drops(file, code)
      waived = @approved_drops.select { |a| a['migration'] == file.path }.filter_map do |approval|
        statement = plain_drop(approval['table'])
        next unless code.match?(statement)

        code = code.sub(statement, '')
        finding(:warn, file, :approved_table_drop,
                "drops `#{approval['table']}` for good; Scott approved it on #{approval['date']} " \
                "(#{ApprovedTableDrops::PATH})")
      end
      [code, waived]
    end

    # A whole `drop_table` statement naming only this table. More tables, any
    # option but `if_exists: true` (`force: :cascade`, say), another receiver
    # or a block doesn't match, and so stays a hard stop.
    def plain_drop(table)
      args = /(?::#{table}|"#{table}"|'#{table}')(?:,[ \t]*if_exists:[ \t]*true)?/
      /(?<![\w.:])drop_table(?:[ \t]+#{args}|\(#{args}\))[ \t]*(?=[;}]|$)/
    end

    def reversibility_findings(file, code)
      list = []
      if code.include?('IrreversibleMigration')
        list << finding(:fail, file, :irreversible,
                        'raises IrreversibleMigration')
      end
      if code.match?(/def up\b/) && !code.match?(/def down\b/)
        list << finding(:fail, file, :irreversible, 'defines `up` without `down`')
      end
      change = method_body(code, 'change')
      return list unless change

      { /\bexecute\b/ => '`execute` inside `change` cannot be reversed; use up/down or reversible',
        /\bchange_column\s/ => '`change_column` inside `change` cannot be reversed',
        /\bchange_column_default\b(?!.*\bfrom:)/ => '`change_column_default` needs `from:` and `to:` to reverse',
        /\b(update_all|find_each|update_column)\b/ => 'data changes inside `change` are not reversed; use up/down' }
        .each do |re, msg|
        list << finding(:fail, file, :irreversible, msg) if re.match?(change)
      end
      list
    end

    def live_table_findings(file, code, created)
      list = []
      on_live = lambda do |verb|
        code.scan(/\b#{verb}\s+:?["']?(\w+)["']?(.*)$/).select { |t, _| live?(t, created) }
      end

      on_live.call('add_index').each do |table, rest|
        next if rest.include?('algorithm: :concurrently')

        list << finding(:fail, file, :blocking_index,
                        "add_index on live table `#{table}` needs `algorithm: :concurrently`")
      end
      on_live.call('add_reference').each do |table, rest|
        next if rest.match?(/index:\s*(false|\{[^}]*concurrently)/)

        list << finding(:fail, file, :blocking_index,
                        "add_reference on live table `#{table}` indexes it with a lock; " \
                        'pass `index: false` and add a concurrent index')
      end
      if code.include?('algorithm: :concurrently') && !code.include?('disable_ddl_transaction!')
        list << finding(:fail, file, :concurrent_in_transaction, 'concurrent index needs `disable_ddl_transaction!`')
      end
      %w[rename_column rename_table].each do |verb|
        next unless code.match?(/\b#{verb}\b/)

        list << finding(:fail, file, :breaks_old_code,
                        "#{verb} breaks the code still running during deploy; " \
                        'add the new name, backfill, switch reads, drop later')
      end
      on_live.call('change_column').map(&:first).each do |table|
        list << finding(:fail, file, :breaks_old_code,
                        "change_column rewrites live table `#{table}`; add a new column instead")
      end
      on_live.call('add_column').each do |table, rest|
        next unless rest.match?(/null:\s*false/) && !rest.include?('default:')

        list << finding(:fail, file, :not_null_without_default,
                        "NOT NULL column on live table `#{table}` without a default fails on existing rows")
      end
      on_live.call('add_foreign_key').each do |table, rest|
        next if rest.include?('validate: false')

        list << finding(:warn, file, :validating_fk,
                        "add_foreign_key on `#{table}` validates every row under lock; " \
                        'consider `validate: false` then validate_foreign_key')
      end
      list
    end

    # Constraints that Postgres checks against every existing row while it
    # holds a lock that blocks writes. `down` is left out: relaxing a
    # constraint on a rollback scans nothing.
    def constraint_findings(file, code, created)
      forward = code.sub(/def down\b.*?^\s{2}end\b/m, '')
      on_live = lambda do |verb|
        forward.scan(/\b#{verb}\s+:?["']?(\w+)["']?(.*)$/).select { |t, _| live?(t, created) }
      end
      list = []
      on_live.call('change_column_null').each do |table, rest|
        next unless rest.match?(/,\s*false\b/)

        list << finding(:fail, file, :blocking_not_null,
                        "change_column_null on live table `#{table}` scans it under lock; " \
                        'use DbIntegrity::SafeConstraints#enforce_not_null')
      end
      on_live.call('add_check_constraint').each do |table, rest|
        next if rest.include?('validate: false')

        list << finding(:fail, file, :validating_check,
                        "add_check_constraint on live table `#{table}` validates every row under lock; " \
                        'pass `validate: false`, then validate_check_constraint')
      end
      list
    end

    def backfill_findings(file, code)
      return [] unless code.match?(/\b(find_each|update_all|update_column|\.each\b)/)

      [finding(:warn, file, :backfill_in_migration,
               'backfills in a migration run in the release phase; keep them small and fast, ' \
               'else move to an idempotent rake task (migration skill)')]
    end

    def ordering_findings(file)
      version = file.path[%r{db/migrate/(\d+)_}, 1].to_i
      return [] unless @base_version && version <= @base_version

      [finding(:fail, file, :out_of_order,
               "version #{version} is not newer than main's schema version #{@base_version}; regenerate the migration")]
    end

    def schema_findings
      return [] if migrations.empty?

      schema = @diff['db/schema.rb']
      unless schema
        return [Finding.new(level: :fail, file: 'db/schema.rb', rule: :schema_not_updated,
                            message: 'migrations added but db/schema.rb unchanged')]
      end

      newest = migrations.map { |f| f.path[%r{db/migrate/(\d+)_}, 1].to_i }.max
      declared = schema.added_text[/define\(version:\s*([\d_]+)\)/, 1]&.delete('_')&.to_i
      return [] if declared.nil? || declared == newest

      [Finding.new(level: :fail, file: 'db/schema.rb', rule: :schema_version,
                   message: "schema.rb version #{declared} != newest migration #{newest}; " \
                            'run db:migrate and commit schema.rb')]
    end

    def live?(table, created) = @existing.include?(table) && !created.include?(table)

    def method_body(code, name)
      code[/def #{name}\b(.*?)^\s{2}end\b/m, 1]
    end

    def strip_comments(src) = src.lines.reject { |l| l.strip.start_with?('#') }.join

    def finding(level, file, rule, message) = Finding.new(level: level, file: file.path, rule: rule, message: message)
  end
end
