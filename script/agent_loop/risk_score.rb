# frozen_string_literal: true

require 'json'
require_relative 'diff'
require_relative 'new_flag_entries'

module AgentLoop
  # Decides whether a card's PR can merge without Scott, from the diff alone
  # plus a SimpleCov resultset from a test run on the branch.
  #
  # Two parts:
  #   * structural risk: how big the change is and which sensitive areas it
  #     touches. Tests can't lower this; it sets the TIER.
  #   * confidence: what the tier demands from tests (changed-line coverage,
  #     request specs for controllers, system/e2e tests for UI). Missing pieces
  #     are GAPS, and the QA agent (risk-gaps mode) closes gaps until there are none.
  #
  # Verdicts: auto_merge (no gaps), more_tests (gaps listed), unknown (no
  # coverage to judge from), hard_stop (a category only Scott decides).
  class RiskScore
    HARD_STOPS = {
      secrets: {
        why: 'credentials, keys or env files',
        paths: [%r{\Aconfig/credentials}, %r{\Aconfig/master\.key\z}, %r{(\A|/)\.env(\.|\z)},
                /\.(pem|p8|p12|key|mobileprovision)\z/],
        text: [/AKIA[0-9A-Z]{16}/, /-----BEGIN [A-Z ]*PRIVATE KEY-----/, /\bsk-[A-Za-z0-9]{20,}/,
               /\bgh[pousr]_[A-Za-z0-9]{30,}/, /xox[baprs]-[A-Za-z0-9-]{10,}/]
      },
      billing: {
        why: 'AI spend caps, paid services or dyno/add-on config',
        paths: [%r{\Alib/azure_service\.rb\z}, %r{\Adocs/azure_cost_controls\.md\z}, %r{\Alib/tasks/azure\.rake\z},
                /\AProcfile\z/, /\Aapp\.json\z/]
      },
      user_data_deletion: {
        why: 'drops or deletes stored user data',
        scope: %r{\A(db/migrate|lib/tasks|db/seeds)},
        text: [/\b(drop_table|remove_column|remove_columns|remove_reference|remove_belongs_to)\b/,
               /\.(delete_all|destroy_all|destroy!?|delete)\b/, /\b(DELETE\s+FROM|TRUNCATE|DROP\s+(TABLE|COLUMN))\b/i]
      },
      app_store: {
        why: 'iOS app or App Store submission (needs a supervised bin/ios-test and Apple review)',
        paths: [%r{\Aios/}, %r{\Afastlane/}, %r{\A\.github/workflows/ios\.yml\z}]
      },
      gate_integrity: {
        why: "changes the loop's own gates, CI, lint or security config",
        paths: [%r{\A\.github/}, %r{\Abin/(verify|risk-score|migration-guard|secret-scan)\z},
                %r{\Ascript/agent_loop/}, %r{\Ascript/ci/}, %r{\Abin/ci-},
                %r{\A\.claude/}, %r{\Adocs/agent_workflow\.md\z}, /\A\.rubocop/,
                %r{\Aspec/support/prosopite\.rb\z}, %r{\Aspec/(spec|rails)_helper\.rb\z}, /\A\.gitleaks\.toml\z/,
                %r{\A\.githooks/}, %r{\Aconfig/brakeman\.ignore\z}, /\Aplaywright(\.visual)?\.config\.ts\z/,
                /\Avitest\.config/,
                # The lint gates behind docs/engineering_principles.md.
                %r{\Abin/lint\z}, /\A\.erb_lint\.yml\z/, %r{\A\.erb_linters/}, %r{\Alib/rubocop/},
                /\Aeslint\.config/, %r{\Ae2e/tsconfig\.json\z},
                # What every agent reads as its instructions or rubric, and the
                # loop's other gate scripts: a card steered by injected text
                # must not be able to rewrite them (docs/untrusted_input.md).
                /\A(CLAUDE|AGENTS)\.md\z/, %r{\Awork/strategy\.md\z}, %r{\Awork/cards/_template\.md\z},
                %r{\Adocs/(untrusted_input|engineering_principles|ci|deploy_runbook)\.md\z}, /\A\.mcp\.json\z/,
                %r{\Adocs/feature_flags\.yml\z},
                %r{\Abin/(flag|sentry-sync|release-watch|untrusted-scan|changed-lines-coverage|tests-accompany-code|
                         mutation-test|post-deploy-check|app-map|catch-up-check|linkedin-post|test-hygiene|
                         agent-scenarios)\z}x,
                %r{\Aconfig/mutation\.yml\z}, %r{\Ascript/test_reliability/},
                # The specs that hold the agents' prompts to their rules.
                %r{\Aspec/agent_loop/(contracts/|scenarios)}]
      }
    }.freeze

    # A test that was switched off or focused is never "more confidence".
    DISABLED_TEST = Regexp.union(
      /\b(xit|xdescribe|xcontext|xspecify)\b/, /^\s*(skip|pending)\b/,
      /\b(it|test|describe)\.(skip|only)\(/, /\btest\.fixme\(/
    )

    # Caps that keep Skipper's Azure bill bounded live as constants in AiController.
    AI_CAP_LINE = /\b[A-Z_]*(LIMIT|CAP|MAX|BUDGET)[A-Z_]*\b/

    AREAS = [
      [:auth, 20, [%r{\Aapp/controllers/(users/|application_controller\.rb|dev_sessions_controller\.rb)},
                   %r{\Aapp/controllers/concerns/}, %r{\Aapp/models/user\.rb\z},
                   %r{\Aconfig/initializers/(devise|rack_attack)}, %r{\Aapp/views/devise/}]],
      [:spot_privacy, 20, [%r{\Aapp/models/spot\.rb\z}, %r{\Aapp/(controllers|views)/(public_spots|sitemap|spots)},
                           %r{\Aapp/javascript/controllers/map}, %r{\Aapp/controllers/api/}]],
      [:skipper_ai, 15,
       [%r{\Aapp/controllers/ai_controller\.rb\z}, %r{\Aapp/views/ai/}, %r{\Aapp/models/(chat|message)\.rb\z}]],
      [:schema, 15, [%r{\Adb/migrate/}, %r{\Adb/schema\.rb\z}]],
      [:feed, 10, [%r{\Aapp/(controllers|views)/(feed|discover)}, %r{\Aapp/services/(feed_|angler_ranker)}]],
      [:moderation_blocks, 10, [%r{\Aapp/models/(report|block)\.rb\z}, %r{\Aapp/models/concerns/reportable\.rb\z},
                                %r{\Aapp/controllers/(reports|blocks)_controller\.rb\z},
                                %r{\Aapp/controllers/admin/reports}, %r{\Aapp/jobs/moderate}]],
      [:ios_contract, 10, [%r{\Aapp/views/.*\+app\.}, %r{\Aapp/views/layouts/application\+app}, /bridge/]],
      [:dependencies, 10, [/\AGemfile(\.lock)?\z/, /\A(package\.json|yarn\.lock)\z/]],
      [:config, 15, [%r{\Aconfig/(?!locales/|tours/|routes\.rb)}]],
      [:routes, 5, [%r{\Aconfig/routes\.rb\z}]],
      [:jobs_mail, 5, [%r{\Aapp/(jobs|mailers)/}, %r{\Aapp/views/[a-z_]*mailer/}]],
      [:admin, 5, [%r{\Aapp/(controllers|views)/admin/}, %r{\Aapp/services/admin_metrics}]]
    ].freeze

    # Any added line that names raw coordinates outside the Spot model is a
    # privacy-sensitive change even if the file isn't on the list above.
    COORDINATE_TEXT = /\b(lat|long|latitude|longitude|lng)\b/

    TIERS = {
      low: { max_points: 15, coverage: 0.80 },
      medium: { max_points: 40, coverage: 0.90 },
      high: { max_points: Float::INFINITY, coverage: 0.95 }
    }.freeze

    EXIT_CODES = { auto_merge: 0, more_tests: 1, hard_stop: 2, unknown: 3 }.freeze

    attr_reader :diff

    # coverage: a parsed SimpleCov .resultset.json (Hash) or nil.
    # repo_files: every path in the head tree (to find existing specs).
    # registry: { before:, after: } text of docs/feature_flags.yml at the
    # merge base and head, so a diff that only adds new off entries isn't a
    # gate_integrity stop (NewFlagEntries); nil keeps every change a stop.
    def initialize(diff:, coverage:, repo_files:, registry: nil)
      @diff = diff
      @registry = registry
      @coverage = coverage && merge_coverage(coverage)
      @repo_files = repo_files
    end

    def result
      @result ||= begin
        hard = hard_stops
        gaps = hard.empty? ? confidence_gaps : []
        {
          verdict: verdict(hard, gaps),
          tier: tier,
          structural_points: structural_points,
          factors: factors,
          hard_stops: hard,
          coverage: coverage_summary,
          required: TIERS[tier].slice(:coverage).merge(requirements),
          gaps: gaps,
          lines_changed: diff.lines_changed,
          files_changed: diff.files.size
        }
      end
    end

    def exit_code = EXIT_CODES.fetch(result[:verdict])

    def hard_stops
      HARD_STOPS.flat_map { |category, rule| hard_stop_hits(category, rule) } +
        disabled_test_hits + ai_cap_hits
    end

    def factors
      list = AREAS.filter_map do |name, points, patterns|
        hits = runtime_paths.select { |p| patterns.any? { |re| re.match?(p) } }
        { area: name, points: points, files: hits } if hits.any?
      end
      coord = coordinate_hits
      list << { area: :raw_coordinates, points: 15, files: coord } if coord.any? && list.none? do |f|
        f[:area] == :spot_privacy
      end
      size = size_points
      list << { area: :size, points: size, files: [] } if size.positive?
      list
    end

    def structural_points = factors.sum { |f| f[:points] }

    # Tests and docs don't add structural risk; they're how risk gets paid down.
    def runtime_paths = diff.paths.grep_v(%r{\A(spec|e2e|e2e-visual|docs|work)/|\.md\z})

    def tier
      TIERS.find { |_name, t| structural_points <= t[:max_points] }.first
    end

    def report
      r = result
      lines = ["Risk: #{r[:verdict]}  (tier #{r[:tier]}, #{r[:structural_points]} structural points, " \
               "#{r[:files_changed]} files, #{r[:lines_changed]} lines)"]
      r[:hard_stops].each { |h| lines << "  HARD STOP #{h[:category]}: #{h[:file]} (#{h[:why]})" }
      r[:factors].each { |f| lines << "  +#{f[:points]} #{f[:area]} #{f[:files].first(3).join(', ')}" }
      cov = r[:coverage]
      lines << if cov[:available]
                 "  changed-line coverage #{(cov[:ratio] * 100).round(1)}% (#{cov[:covered]}/#{cov[:executable]}), " \
                   "tier needs #{(r[:required][:coverage] * 100).round}%"
               else
                 '  no coverage/.resultset.json: run bin/rspec on this branch first'
               end
      r[:gaps].each do |g|
        lines << "  GAP #{g[:kind]}: #{g[:file] || g[:files]&.join(', ')} #{g[:lines]&.inspect} -> #{g[:need]}"
      end
      lines.join("\n")
    end

    # ---- CLI --------------------------------------------------------------

    def self.cli(argv, out: $stdout)
      opts = { base: 'origin/main', head: 'HEAD', coverage: 'coverage/.resultset.json', json: false }
      until argv.empty?
        case (arg = argv.shift)
        when '--base' then opts[:base] = argv.shift
        when '--head' then opts[:head] = argv.shift
        when '--coverage' then opts[:coverage] = argv.shift
        when '--json' then opts[:json] = true
        else raise ArgumentError, "unknown option #{arg}"
        end
      end

      diff = Diff.from_git(base: opts[:base], head: opts[:head])
      coverage = File.exist?(opts[:coverage]) ? JSON.parse(File.read(opts[:coverage])) : nil
      files = IO.popen(['git', 'ls-tree', '-r', '--name-only', opts[:head]], &:read).split("\n")
      scorer = new(diff: diff, coverage: coverage, repo_files: files,
                   registry: registry_texts(diff, opts[:base], opts[:head]))
      opts[:json] ? out.puts(JSON.pretty_generate(scorer.result)) : out.puts(scorer.report)
      scorer.exit_code
    end

    # docs/feature_flags.yml at the merge base (what `base...head` diffs
    # against) and at head, read only when the diff touches it.
    def self.registry_texts(diff, base, head)
      return nil unless diff[NewFlagEntries::PATH]

      merge_base = IO.popen(['git', 'merge-base', base, head], &:read).strip
      texts = [merge_base, head].map do |ref|
        IO.popen(['git', 'show', "#{ref}:#{NewFlagEntries::PATH}"], err: File::NULL, &:read)
          .then { |t| Process.last_status.success? && !ref.empty? ? t : nil }
      end
      texts.all? ? { before: texts[0], after: texts[1] } : nil
    end

    private

    def verdict(hard, gaps)
      return :hard_stop if hard.any?
      return :unknown if @coverage.nil? && changed_ruby_files.any?

      gaps.empty? ? :auto_merge : :more_tests
    end

    def hard_stop_hits(category, rule)
      diff.files.filter_map do |f|
        next if rule[:scope] && !rule[:scope].match?(f.path)

        path_hit = rule[:paths]&.any? { |re| re.match?(f.path) || re.match?(f.old_path) }
        text_hit = rule[:text]&.find { |re| re.match?(forward_text(f)) }
        next unless path_hit || text_hit
        next if category == :gate_integrity && !text_hit && new_flag_entries_only?(f)

        { category: category, file: f.path, why: rule[:why] }
      end
    end

    def new_flag_entries_only?(file)
      return false unless file.path == NewFlagEntries::PATH && file.old_path == file.path && @registry

      NewFlagEntries.only_new_entries?(diff: diff, before: @registry[:before], after: @registry[:after])
    end

    # A migration's `down` only runs on rollback, where removing what `up`
    # added is the point, so it doesn't count as deleting data.
    def forward_text(file)
      return file.added_text unless file.path.start_with?('db/migrate/')

      file.added_text.sub(/def down\b.*?^\s{2}end\b/m, '')
    end

    def disabled_test_hits
      diff.select { |f| test_file?(f.path) }.filter_map do |f|
        bad = f.added.values.find { |l| DISABLED_TEST.match?(l) }
        deleted = f.deleted? && f.removed.any? { |l| l =~ /\b(it|test|scenario)\b/ }
        next unless bad || deleted

        { category: :gate_integrity, file: f.path,
          why: bad ? "disables or focuses a test: #{bad.strip}" : 'deletes a test file' }
      end
    end

    def ai_cap_hits
      f = diff['app/controllers/ai_controller.rb'] or return []
      changed = f.added.values + f.removed
      return [] unless changed.any? { |l| AI_CAP_LINE.match?(l) }

      [{ category: :billing, file: f.path, why: 'changes a Skipper prompt cap (AI spend)' }]
    end

    def coordinate_hits
      diff.select { |f| f.path.start_with?('app/') && f.path != 'app/models/spot.rb' }
          .select { |f| f.added.values.any? { |l| COORDINATE_TEXT.match?(l) } }
          .map(&:path)
    end

    def size_points
      n = diff.lines_changed
      pts = if n > 600 then 20
            elsif n > 300 then 12
            elsif n > 120 then 6
            else 0
            end
      pts + (diff.files.size > 20 ? 5 : 0)
    end

    # ---- confidence -------------------------------------------------------

    def requirements
      {
        request_spec_per_controller: tier != :low,
        request_spec_changed_per_controller: tier == :high,
        ui_test_for_ui_changes: tier != :low,
        spec_for_new_ruby_files: true
      }
    end

    def confidence_gaps
      gaps = []
      gaps.concat(coverage_gaps)
      gaps.concat(new_file_gaps)
      gaps.concat(controller_gaps) if requirements[:request_spec_per_controller]
      gaps.concat(ui_gaps) if requirements[:ui_test_for_ui_changes]
      gaps
    end

    def coverage_gaps
      return [] if @coverage.nil?

      summary = coverage_summary
      return [] if summary[:ratio] >= TIERS[tier][:coverage]

      summary[:uncovered].map do |path, lines|
        { kind: :uncovered_lines, file: path, lines: lines,
          need: "changed-line coverage #{pct(summary[:ratio])}% < #{pct(TIERS[tier][:coverage])}% " \
                "for a #{tier}-risk change" }
      end
    end

    def new_file_gaps
      diff.select { |f| f.new_file? && app_ruby?(f.path) && !f.path.start_with?('app/views/') }.filter_map do |f|
        next if spec_candidates(f.path).any? { |s| @repo_files.include?(s) }

        { kind: :missing_spec, file: f.path, need: "a spec at #{spec_candidates(f.path).first}" }
      end
    end

    def controller_gaps
      diff.select { |f| !f.deleted? && f.path.match?(%r{\Aapp/controllers/.+_controller\.rb\z}) }.filter_map do |f|
        specs = request_specs_for(f.path)
        if requirements[:request_spec_changed_per_controller]
          next if specs.any? { |s| diff.paths.include?(s) }

          { kind: :request_spec_not_updated, file: f.path,
            need: "update or add #{request_spec_path(f.path)} in this PR (high-risk change)" }
        else
          next if specs.any? { |s| @repo_files.include?(s) || diff.paths.include?(s) }

          { kind: :missing_request_spec, file: f.path, need: "a request spec at #{request_spec_path(f.path)}" }
        end
      end
    end

    def ui_gaps
      ui = diff.select { |f| !f.deleted? && ui_file?(f.path) }.map(&:path)
      return [] if ui.empty?
      return [] if diff.paths.any? { |p| p.match?(%r{\A(spec/system/|spec/javascript/|e2e/|spec/requests/)}) }

      [{ kind: :ui_untested, files: ui,
         need: 'a system spec, request spec, Vitest or Playwright test in this PR that exercises the changed UI' }]
    end

    # ---- coverage ---------------------------------------------------------

    def coverage_summary
      return { available: false } if @coverage.nil?

      covered = 0
      total = 0
      uncovered = {}
      changed_ruby_files.each do |f|
        hits = coverage_for(f.path)
        f.added.each do |line_no, text|
          next if text.strip.empty? || text.strip.start_with?('#')

          state = hits.nil? ? 0 : hits[line_no - 1] # nil = not executable
          next if state.nil?

          total += 1
          if state.to_i.positive?
            covered += 1
          else
            (uncovered[f.path] ||= []) << line_no
          end
        end
      end
      { available: true, ratio: total.zero? ? 1.0 : (covered.to_f / total).round(4), covered: covered,
        executable: total, uncovered: uncovered }
    end

    def changed_ruby_files
      diff.select { |f| !f.deleted? && app_ruby?(f.path) && !f.path.start_with?('app/views/') }
    end

    # Resultset paths are absolute on whichever machine ran the suite (and
    # parallel CI legs may differ), so match on the repo-relative suffix.
    def coverage_for(path)
      keys = @coverage.keys.select { |k| k == path || k.end_with?("/#{path}") }
      keys.map { |k| @coverage[k] }.reduce { |a, b| merge_lines(a, b) }
    end

    # SimpleCov's resultset is { suite => { 'coverage' => { abs_path => { 'lines' => [...] } } } };
    # parallel CI legs produce several suites, so take the max hit per line.
    def merge_coverage(resultset)
      merged = {}
      resultset.each_value do |suite|
        (suite['coverage'] || {}).each do |path, data|
          lines = data.is_a?(Hash) ? data['lines'] : data
          merged[path] = merge_lines(merged[path], lines)
        end
      end
      merged
    end

    def merge_lines(old, new)
      return new if old.nil?

      old.zip(new).map { |a, b| a.nil? && b.nil? ? nil : [a.to_i, b.to_i].max }
    end

    # ---- paths ------------------------------------------------------------

    def pct(ratio) = (ratio * 100).round

    def app_ruby?(path) = path.match?(%r{\A(app|lib)/.+\.rb\z})
    def test_file?(path) = path.match?(%r{\A(spec/.+_spec\.rb|spec/javascript/.+\.test\.js|e2e/.+\.spec\.ts)\z})

    def ui_file?(path)
      path.match?(%r{\Aapp/(views/.+\.erb|javascript/.+\.js|assets/stylesheets/.+\.scss|components/)}) &&
        !path.match?(%r{\Aapp/views/[a-z_]*mailer/})
    end

    def spec_candidates(path)
      rel = path.delete_prefix('app/').sub(%r{\Alib/}, 'lib/').sub(/\.rb\z/, '_spec.rb')
      cands = ["spec/#{rel}"]
      cands << request_spec_path(path) if path.include?('_controller.rb')
      cands
    end

    def request_spec_path(controller_path)
      name = controller_path.delete_prefix('app/controllers/').delete_suffix('_controller.rb')
      "spec/requests/#{name}_spec.rb"
    end

    def request_specs_for(controller_path)
      name = controller_path.delete_prefix('app/controllers/').delete_suffix('_controller.rb')
      leaf = File.basename(name)
      all = (@repo_files + diff.paths).uniq
      all.select do |p|
        p.start_with?('spec/requests/', 'spec/controllers/') && p.end_with?('_spec.rb') &&
          (p.include?(name) || File.basename(p).start_with?(leaf))
      end
    end
  end
end
