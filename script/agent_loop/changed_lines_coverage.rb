# frozen_string_literal: true

require 'coverage'
require 'json'
require 'optparse'
require 'ripper'
require_relative 'diff'

module AgentLoop
  # The changed-lines coverage gate (bin/changed-lines-coverage).
  #
  # The whole-app floor (spec/coverage/floor.rb) cannot see one new untested
  # method: the total barely moves. This looks only at the executable lines a
  # change adds or edits in app/, lib/ (Ruby) and app/javascript/ (JS) and
  # requires every one of them, and every branch arm they introduce, to have
  # been run by the test suite. Plain Ruby, standard library only, no Rails.
  #
  # The only way past it without a test is a coverage skip comment that carries
  # its reason on the same line; every skip a change adds is listed in the
  # summary so it is visible to whoever (or whatever) reviews the change.
  module ChangedLinesCoverage
    # Files whose changed lines are gated.
    RUBY_SCOPE = [%r{\Aapp/.+\.rb\z}, %r{\Alib/.+\.(?:rb|rake)\z}].freeze
    JS_SCOPE = [%r{\Aapp/javascript/.+\.js\z}].freeze

    # Never gated, even when a path above matches: files a tool writes, and
    # migrations (run once against real data, exercised by the upgrade-path and
    # rollback-safety workflows, not by RSpec). Keep this list short.
    EXCLUDED = [
      %r{\Adb/},                                # migrations, schema, seeds data
      %r{\Aapp/assets/builds/},                 # esbuild / Sass output
      %r{\Aapp/javascript/controllers/index\.js\z} # `stimulus:manifest:update` output
    ].freeze

    Uncovered = Struct.new(:path, :line, :text, keyword_init: true)
    UntakenBranch = Struct.new(:path, :line, :text, :arm, keyword_init: true)
    Uncalled = Struct.new(:path, :line, :text, :name, keyword_init: true)
    Skip = Struct.new(:path, :line, :text, :reason, :changed_lines, :added, keyword_init: true)

    # A branch condition and its arms, in one shape for Ruby and JS.
    Branch = Struct.new(:type, :line, :arms, keyword_init: true)
    Arm = Struct.new(:type, :line, :hits, keyword_init: true)
    # A method definition (Ruby only): its first and last line and its calls.
    MethodDef = Struct.new(:name, :from, :to, :hits, keyword_init: true)

    # Merged SimpleCov results: one or more `.resultset.json` files (one per
    # RSpec leg on CI), hits summed per line and per branch arm.
    class RubyCoverage
      BRANCH_KEY = /\A\[:"?([^",]+)"?, \d+, (\d+), \d+, \d+, \d+\]\z/
      # `["Spot", :display_lat, 40, 2, 42, 5]`: class, name, first line, column, last line, column.
      METHOD_KEY = /, :"?(.+?)"?, (\d+), \d+, (\d+), \d+\]\z/

      def self.load(paths)
        new(paths.flat_map { |path| JSON.parse(File.read(path)).values.map { |run| run.fetch('coverage') } })
      end

      def initialize(coverages)
        @lines = {}
        @branches = {}
        @methods = {}
        coverages.each { |coverage| coverage.each { |file, data| merge(file, data) } }
      end

      # Per-line hits (nil = not executable), or nil when no run loaded the file.
      def lines(path) = @lines[key_for(path)]

      def branches(path)
        (@branches[key_for(path)] || {}).map do |condition, arms|
          type, line = parse(condition)
          Branch.new(type:, line:, arms: arms.map do |arm, hits|
            Arm.new(type: parse(arm)[0], line: parse(arm)[1], hits:)
          end)
        end
      end

      # Method definitions with their call counts (`enable_coverage :method` in
      # spec/coverage/profile.rb). Line coverage counts a one-line method as
      # run when the file loads, because `def` and body share the line; the
      # call count is what shows that nothing ever called it.
      def methods(path)
        (@methods[key_for(path)] || {}).filter_map do |key, hits|
          match = METHOD_KEY.match(key) or next
          MethodDef.new(name: match[1], from: match[2].to_i, to: match[3].to_i, hits:)
        end
      end

      private

      def merge(file, data)
        lines = data['lines'] || []
        merged = (@lines[file] ||= [])
        lines.each_with_index { |hits, i| merged[i] = hits.nil? ? merged[i] : merged[i].to_i + hits }
        (data['branches'] || {}).each do |condition, arms|
          into = ((@branches[file] ||= {})[condition] ||= Hash.new(0))
          arms.each { |arm, hits| into[arm] += hits.to_i }
        end
        (data['methods'] || {}).each { |key, hits| (@methods[file] ||= Hash.new(0))[key] += hits.to_i }
      end

      def parse(key)
        match = BRANCH_KEY.match(key) or raise ArgumentError, "unreadable branch key #{key.inspect}"
        [match[1], match[2].to_i]
      end

      # Results are keyed by the absolute path of the checkout that recorded
      # them, which is not always this one (a CI artifact read locally).
      def key_for(path)
        @keys ||= {}
        @keys[path] ||= @lines.keys.select { |key| key == path || key.end_with?("/#{path}") }.min_by(&:size)
      end
    end

    # Vitest's `coverage-final.json` (Istanbul format, written by the `json`
    # reporter in vitest.config.js).
    class JsCoverage
      def self.load(path) = new(JSON.parse(File.read(path)))

      def initialize(report)
        @report = report
      end

      def lines(path)
        file = file_for(path) or return nil

        file.fetch('statementMap').each_with_object([]) do |(id, location), lines|
          index = location.dig('start', 'line') - 1
          lines[index] = [lines[index].to_i, file.dig('s', id).to_i].max
        end
      end

      # Istanbul counts a function's body as its own statement, so an uncalled
      # one-line function already shows up as an unrun line.
      def methods(_path) = []

      def branches(path)
        file = file_for(path) or return []

        file.fetch('branchMap').map do |id, branch|
          line = branch['line'] || branch.dig('loc', 'start', 'line')
          arms = branch.fetch('locations').each_with_index.map do |location, index|
            Arm.new(type: "arm #{index + 1}", line: location.dig('start', 'line') || line,
                    hits: file.dig('b', id, index).to_i)
          end
          Branch.new(type: branch['type'], line:, arms:)
        end
      end

      private

      def file_for(path)
        key = @report.keys.select { |name| name == path || name.end_with?("/#{path}") }.min_by(&:size)
        key && @report[key]
      end
    end

    # Coverage skip comments in a Ruby file: `# :nocov:` toggles and SimpleCov's
    # `# simplecov:disable` / `# simplecov:enable` (block, or inline after code).
    class RubySkips
      NOCOV = /\A#\s*:nocov:(.*)\z/m
      CATEGORY = /(?:line|branch|method)/
      DIRECTIVE = /#\s*simplecov\s*:\s*(disable|enable)\b(?:\s+(#{CATEGORY}(?:\s*,\s*#{CATEGORY})*)\b)?(.*)\z/m

      Region = Struct.new(:from, :to, :line, :reason, :categories, keyword_init: true)

      attr_reader :regions

      def initialize(source)
        @lines = source.lines
        @regions = []
        open = {}
        comments(source).each { |line, column, text| read(line, column, text.strip, open) }
        open.each_value { |region| close(region, @lines.size) }
        @regions.sort_by!(&:from)
      end

      def skipped?(line, category = :line)
        @regions.any? { |region| region.categories.include?(category) && line.between?(region.from, region.to) }
      end

      private

      def comments(source)
        Ripper.lex(source).filter_map { |(line, column), type, text| [line, column, text] if type == :on_comment }
      end

      def read(line, column, text, open)
        inline = !@lines[line - 1].to_s.byteslice(0, column).to_s.strip.empty?
        if !inline && (match = NOCOV.match(text))
          open[:nocov] ? close(open.delete(:nocov), line) : open[:nocov] = region(line, match[1], nil)
        elsif (match = DIRECTIVE.match(text))
          directive(line, inline, match, open)
        end
      end

      def directive(line, inline, match, open)
        key = [:directive, match[2]]
        if match[1] == 'enable'
          close(open.delete(key), line) if open[key]
        elsif inline
          close(region(line, match[3], match[2]), line)
        else
          open[key] ||= region(line, match[3], match[2])
        end
      end

      def region(line, reason, categories)
        categories = categories ? categories.split(/\s*,\s*/).map(&:to_sym) : %i[line branch method]
        Region.new(from: line, line:, reason: reason.to_s.sub(/\A[\s:—–-]+/, '').strip, categories:)
      end

      def close(region, line)
        region.to = line
        @regions << region
      end
    end

    # Coverage ignore hints in a JS file (`/* v8 ignore next -- reason */` and
    # the istanbul / c8 spellings). Vitest leaves hinted code out of the report,
    # so these only need listing, with the reason they give.
    class JsSkips
      HINT = /\b(?:v8|c8|istanbul)\s+ignore\s+(next|start|stop|if|else|file)\b(?:\s+\d+)?(.*)/

      Region = Struct.new(:from, :to, :line, :reason, :closing, keyword_init: true)

      attr_reader :regions

      def initialize(source)
        @regions = source.lines.each_with_index.filter_map do |text, index|
          match = HINT.match(text) or next
          reason = match[2].sub(%r{\*/.*\z}m, '').gsub('@preserve', '').sub(/\A[\s:—–-]+/, '').strip
          Region.new(from: index + 1, to: index + 1, line: index + 1, reason:, closing: match[1] == 'stop')
        end.reject(&:closing)
      end

      def skipped?(_line, _category = :line) = false
    end

    # One language's check over a diff.
    class Check
      attr_reader :label, :uncovered, :untaken, :uncalled, :skips, :unmeasured,
                  :executable, :covered, :arms, :arms_taken

      def initialize(label:, scope:, coverage:, skips_class:, diff:, root:) # rubocop:disable Metrics/ParameterLists -- all required keywords, so a caller cannot swap two of them
        @label = label
        @scope = scope
        @coverage = coverage
        @skips_class = skips_class
        @root = root
        @uncovered = []
        @untaken = []
        @uncalled = []
        @skips = []
        @unmeasured = []
        @executable = @covered = @arms = @arms_taken = 0
        files(diff).each { |file| check(file) }
      end

      def files(diff)
        diff.select do |file|
          !file.deleted? && file.added.any? &&
            @scope.any? { |pattern| pattern.match?(file.path) } && EXCLUDED.none? do |pattern|
                                                                     pattern.match?(file.path)
                                                                   end
        end
      end

      def failed?
        uncovered.any? || untaken.any? || uncalled.any? || unmeasured.any? ||
          skips.any? { |skip| skip.added && skip.reason.empty? }
      end

      def any? = @executable.positive? || @arms.positive? || skips.any? || unmeasured.any?

      private

      def check(file)
        full = File.join(@root, file.path)
        return @unmeasured << file.path unless File.file?(full)

        source = File.read(full)
        text = source.lines.map(&:chomp)
        skips = @skips_class.new(source)
        lines = @coverage.lines(file.path) || stub(full)
        return @unmeasured << file.path if lines.nil?

        check_lines(file, lines, skips, text)
        check_branches(file, skips, text)
        check_methods(file, skips, text)
        record_skips(file, skips, text)
      end

      # A Ruby file no spec loaded has no recorded lines: every executable line
      # in it is unrun. `Coverage.line_stub` says which lines are executable.
      def stub(full)
        @skips_class == RubySkips ? Coverage.line_stub(full) : nil
      rescue SyntaxError
        nil
      end

      def check_lines(file, lines, skips, text)
        file.added.each_key do |line|
          hits = lines[line - 1]
          next if hits.nil? || skips.skipped?(line, :line)

          @executable += 1
          if hits.positive?
            @covered += 1
          else
            @uncovered << Uncovered.new(path: file.path, line:,
                                        text: text[line - 1].to_s.strip)
          end
        end
      end

      # A branch belongs to the change when the line that opens it (the `if`,
      # `unless`, `case`, ternary or `&.`) was added or edited, or when the
      # first line of one of its arms was.
      def check_branches(file, skips, text)
        @coverage.branches(file.path).each do |branch|
          next if skips.skipped?(branch.line, :branch)

          branch.arms.each do |arm|
            next unless file.added.key?(branch.line) || file.added.key?(arm.line)
            next if skips.skipped?(arm.line, :branch)

            @arms += 1
            next @arms_taken += 1 if arm.hits.positive?

            @untaken << UntakenBranch.new(path: file.path, line: branch.line, text: text[branch.line - 1].to_s.strip,
                                          arm: "#{branch.type}: `#{arm.type}` (line #{arm.line}) never taken")
          end
        end
      end

      # A method the change adds or edits that no test ever called, although
      # its lines count as run (a one-line `def`, whose line runs on load).
      def check_methods(file, skips, text)
        @coverage.methods(file.path).each do |method|
          next if method.hits.positive? || skips.skipped?(method.from, :method)
          next unless file.added.keys.any? { |line| line.between?(method.from, method.to) }
          next if @uncovered.any? { |item| item.path == file.path && item.line.between?(method.from, method.to) }

          @uncalled << Uncalled.new(path: file.path, line: method.from, text: text[method.from - 1].to_s.strip,
                                    name: method.name)
        end
      end

      def record_skips(file, skips, text)
        skips.regions.each do |region|
          changed = file.added.keys.count { |line| line.between?(region.from, region.to) }
          next if changed.zero?

          @skips << Skip.new(path: file.path, line: region.line, text: text[region.line - 1].to_s.strip,
                             reason: region.reason, changed_lines: changed, added: file.added.key?(region.line))
        end
      end
    end

    # Turns the checks into the Markdown the job summary shows.
    class Report
      def initialize(checks, base:)
        @checks = checks
        @base = base
      end

      def failed? = @checks.any?(&:failed?)

      def to_markdown
        ['## Changed-lines coverage', '', intro, '', *@checks.flat_map { |check| section(check) },
         *(failed? ? how_to_fix : [])].join("\n")
      end

      private

      def intro
        'Every executable line this change adds or edits in `app/`, `lib/` and `app/javascript/` must be run by ' \
          "the test suite, and so must every branch arm it introduces (compared with `#{@base}`)."
      end

      def section(check)
        return ["### #{check.label}", '', 'No changed executable lines in scope.', ''] unless check.any?

        ["### #{check.label}: #{check.failed? ? 'FAILED' : 'ok'}", '',
         "- Changed executable lines run by a test: #{ratio(check.covered, check.executable)}",
         "- Branch arms of changed conditionals taken by a test: #{ratio(check.arms_taken, check.arms)}", '',
         *unmeasured(check), *uncovered(check), *uncalled(check), *untaken(check), *skips(check)]
      end

      def ratio(part, whole)
        if whole.zero?
          'none changed'
        else
          format('%<part>d of %<whole>d (%<percent>.2f%%)', part:, whole:,
                                                            percent: part * 100.0 / whole)
        end
      end

      def unmeasured(check)
        return [] if check.unmeasured.empty?

        ['**Changed files with no coverage data** (not measured, so not proven tested):', '',
         *check.unmeasured.map { |path| "- `#{path}`" }, '']
      end

      def uncovered(check)
        return [] if check.uncovered.empty?

        ['**Changed lines no test runs:**', '', '| File and line | Code |', '| :-- | :-- |',
         *check.uncovered.map { |item| "| `#{item.path}:#{item.line}` | #{code(item.text)} |" }, '']
      end

      def uncalled(check)
        return [] if check.uncalled.empty?

        ['**Changed methods no test calls** (the line runs when the file loads, the method never does):', '',
         '| File and line | Code |', '| :-- | :-- |',
         *check.uncalled.map { |item| "| `#{item.path}:#{item.line}` | #{code(item.text)} |" }, '']
      end

      def untaken(check)
        return [] if check.untaken.empty?

        ['**Changed conditionals with an arm no test takes:**', '',
         '| File and line | Code | Arm |', '| :-- | :-- | :-- |',
         *check.untaken.map do |item|
           "| `#{item.path}:#{item.line}` | #{code(item.text)} | #{item.arm.gsub('|', '\\|')} |"
         end, '']
      end

      def skips(check)
        return [] if check.skips.empty?

        ['**Coverage skips covering changed lines** (each one is an exception a reviewer must agree with):', '',
         '| File and line | Comment | Changed lines skipped | Status |', '| :-- | :-- | --: | :-- |',
         *check.skips.map { |skip| skip_row(skip) }, '']
      end

      def skip_row(skip)
        status = if !skip.added then 'already in the file'
                 elsif skip.reason.empty? then 'ADDED WITHOUT A REASON (fails)'
                 else 'added by this change'
                 end
        "| `#{skip.path}:#{skip.line}` | #{code(skip.text)} | #{skip.changed_lines} | #{status} |"
      end

      def code(text) = "`#{text.gsub('|', '\\|').tr('`', "'")[0, 120]}`"

      def how_to_fix
        ['### How to fix', '',
         'Write the test that runs each listed line and takes each listed arm. Do not add a coverage skip to get ' \
         'past this: a skip is only for code that cannot run under test, and it must say why on the same line ' \
         '(`# :nocov: <reason>` ... `# :nocov:`, `# simplecov:disable <reason>`, ' \
         'or `/* v8 ignore next -- <reason> */`).', '',
         'Reproduce locally (commit first; the check reads the diff between commits):', '',
         '```bash',
         'bin/spec-for --list <file>      # which specs cover the file',
         'bin/rspec <those specs>         # writes coverage/.resultset.json',
         "bin/changed-lines-coverage --only ruby --base #{local_base}",
         'yarn test:coverage              # writes coverage/js/coverage-final.json',
         "bin/changed-lines-coverage --only js --base #{local_base}",
         '```', '',
         'A local run only knows about the specs you ran; CI checks against both RSpec legs merged.', '']
      end

      def local_base = @base.start_with?('HEAD^') ? 'origin/main' : @base
    end

    DEFAULT_RESULTSET = 'coverage/.resultset.json'
    DEFAULT_JS_COVERAGE = 'coverage/js/coverage-final.json'

    module_function

    # diff: AgentLoop::Diff. ruby: RubyCoverage or nil. js: JsCoverage or nil.
    def checks(diff:, ruby: nil, js: nil, root: Dir.pwd) # rubocop:disable Naming/MethodParameterName -- js: names the language and matches the keys coverages(options) returns
      [
        ruby && Check.new(label: 'Ruby (app/, lib/)', scope: RUBY_SCOPE, coverage: ruby, skips_class: RubySkips, diff:,
                          root:),
        js && Check.new(label: 'JavaScript (app/javascript/)', scope: JS_SCOPE, coverage: js, skips_class: JsSkips,
                        diff:, root:)
      ].compact
    end

    def cli(argv, out: $stdout, err: $stderr)
      options = { base: 'origin/main', head: 'HEAD', resultsets: [], js: nil, only: nil, root: Dir.pwd }
      parser(options).parse!(argv)
      diff = Diff.from_git(base: options[:base], head: options[:head], repo: options[:root])
      report = Report.new(checks(diff:, root: options[:root], **coverages(options)), base: options[:base])
      out.puts report.to_markdown
      report.failed? ? 1 : 0
    rescue Errno::ENOENT, JSON::ParserError, ArgumentError, RuntimeError => e # OptionParser errors are RuntimeErrors
      err.puts "changed-lines-coverage: #{e.message}"
      2
    end

    def parser(options)
      OptionParser.new do |opts|
        opts.banner = 'usage: bin/changed-lines-coverage [--only ruby|js] [--base REF] ' \
                      '[--resultset FILE ...] [--js-coverage FILE]'
        opts.on('--base REF', 'compare with the merge base of REF (default origin/main)') { |v| options[:base] = v }
        opts.on('--head REF', 'the change (default HEAD)') { |v| options[:head] = v }
        opts.on('--resultset FILE', 'SimpleCov .resultset.json; repeat to merge several') do |v|
          options[:resultsets] << v
        end
        opts.on('--js-coverage FILE', 'Vitest coverage-final.json') { |v| options[:js] = v }
        opts.on('--only LANGUAGE', %w[ruby js], 'check one language') { |v| options[:only] = v }
        opts.on('--root DIR', 'repository checkout (default: current directory)') { |v| options[:root] = v }
      end
    end

    def coverages(options)
      resultsets = options[:resultsets].empty? ? [File.join(options[:root], DEFAULT_RESULTSET)] : options[:resultsets]
      js = options[:js] || File.join(options[:root], DEFAULT_JS_COVERAGE)
      {
        ruby: options[:only] == 'js' ? nil : RubyCoverage.load(resultsets),
        js: options[:only] == 'ruby' ? nil : JsCoverage.load(js)
      }
    end
  end
end
