# frozen_string_literal: true

# Test hygiene: the things that let a suite go quietly soft. Plain Ruby, no
# Rails boot. Run by bin/test-hygiene (CI: the Lint workflow, .github/workflows/lint.yml).
#
# It fails when the test code contains, without the written justification the
# rule asks for:
#
#   focus      fit / fdescribe / :focus / test.only ...   never allowed: it
#              narrows the run to one test and the rest silently do not run
#   test-off   skip / pending / xit / test.skip / test.fixme / XCTSkip ...
#              needs  `test-off: <reason> | tracking: <where it runs instead,
#              or the card / PR that will turn it back on>`
#   sleep      a fixed sleep / waitForTimeout     needs `sleep-ok: <reason>`
#   retry      anything that re-runs a failed test or step
#                                                 needs `retry-ok: <reason>`
#   order      anything that takes RSpec off random order
#                                                 needs `order-ok: <reason>`
#
# The justification is a comment on the same line or in the comment block
# directly above it. Rules and background: docs/test_reliability.md.
module TestReliability
  module Hygiene
    Offense = Struct.new(:path, :line, :rule, :text, :problem) do
      def to_s = "#{path}:#{line}: [#{rule}] #{problem}\n    #{text.strip}"
    end

    Rule = Struct.new(:name, :pattern, :tag, :hint)

    RUBY_EXAMPLE = '(?:RSpec\.)?(?:it|specify|example|describe|context|feature|scenario)'

    FOCUS_HINT = 'focused tests are never committed: remove the focus'
    OFF_HINT = 'a switched-off test needs `test-off: <reason> | tracking: <where it runs instead, or what turns ' \
               'it back on>` in a comment on this line or directly above'
    SLEEP_HINT = 'wait for the condition instead of a fixed time; if the wait itself is the point, say why with ' \
                 '`sleep-ok: <reason>`'
    RETRY_HINT = 'a retry hides a flaky test: fix the cause, or keep it with `retry-ok: <reason>` and make the ' \
                 'run report that it retried'
    ORDER_HINT = 'the suite runs in random order; a fixed order needs `order-ok: <reason>`'

    RUBY_RULES = [
      Rule.new(:focus, /^\s*(?:RSpec\.)?f(?:it|describe|context|example|specify|feature|scenario)\b[\s(]/, nil,
               FOCUS_HINT),
      Rule.new(:focus, /^\s*#{RUBY_EXAMPLE}\b.*(?::focus\b|\bfocus:\s*true)/, nil, FOCUS_HINT),
      Rule.new(:focus, /\bfilter_run(?:_including|_when_matching)?\b|\binclusion_filter\b/, nil, FOCUS_HINT),
      Rule.new(:'test-off', /^\s*(?:RSpec\.)?x(?:it|describe|context|example|specify|feature|scenario)\b/,
               'test-off', OFF_HINT),
      Rule.new(:'test-off', /^\s*(?:skip|pending)(?:\s*$|\s*\(|\s+(?!=[^=~]))/, 'test-off', OFF_HINT),
      Rule.new(:'test-off', /^\s*#{RUBY_EXAMPLE}\b.*(?::skip\b|:pending\b|\bskip:|\bpending:)/, 'test-off',
               OFF_HINT),
      Rule.new(:'test-off', /\bfilter_run_excluding\b|\bexclusion_filter\b/, 'test-off', OFF_HINT),
      Rule.new(:sleep, /(?:^|[\s;({])sleep(?:\s*\(|\s+[\w.(])/, 'sleep-ok', SLEEP_HINT),
      Rule.new(:retry, /^\s*retry\b|\bretry:\s*\d|:retry\s*=>|\bRSpec::Retry\b|\brspec[-_]retry\b/, 'retry-ok',
               RETRY_HINT),
      Rule.new(:order, /\border:\s*:defined\b|--order\s+defined|\bconfig\.order\s*=(?!\s*:random\b)|register_ordering/,
               'order-ok', ORDER_HINT)
    ].freeze

    JS_RULES = [
      Rule.new(:focus, /\b(?:test|it|describe|suite)(?:\.\w+)*\.only\b|\bf(?:it|describe)\s*\(/, nil, FOCUS_HINT),
      Rule.new(:'test-off',
               /\b(?:test|it|describe|suite)(?:\.\w+)*\.(?:skip|fixme|todo|fails|skipIf|runIf)\b|
                \bx(?:it|describe|test)\s*\(/x,
               'test-off', OFF_HINT),
      Rule.new(:sleep, /\bwaitForTimeout\s*\(/, 'sleep-ok', SLEEP_HINT),
      Rule.new(:retry, /\bretries\s*:(?!\s*0\b)|\bretry\s*:(?!\s*0\b)|--retries[= ](?!0\b)|\.retries\s*\(/,
               'retry-ok', RETRY_HINT)
    ].freeze

    SWIFT_RULES = [
      Rule.new(:'test-off', /\bXCTSkip(?:If|Unless)?\b|\bXCTExpectFailure\b|\bfunc\s+(?:x|disabled_?)test/i,
               'test-off', OFF_HINT),
      Rule.new(:sleep, /(?:\bThread\.sleep|\busleep|(?<![\w.])sleep)\s*\(/, 'sleep-ok', SLEEP_HINT)
    ].freeze

    # Shell, YAML and config: retries only (a workflow has no tests to switch off).
    CONFIG_RULES = [
      Rule.new(:retry,
               %r{-retry-tests-on-failure|-test-iterations|\bnick-(?:fields|invision)/retry\b|\bretry-action\b|
                \brspec[-_]retry\b|--only-failures|--retries[= ](?!0\b)|
                \bretries\s*:(?!\s*0\b)\s*\d|\bretry\s*:(?!\s*0\b)\s*\d}x,
               'retry-ok', RETRY_HINT),
      Rule.new(:order, /--order[= ]defined/, 'order-ok', ORDER_HINT)
    ].freeze

    # What is scanned, and with which rules. Globs are relative to the repo root.
    SCOPES = [
      { globs: %w[spec/**/*.rb], rules: RUBY_RULES, comment: '#' },
      { globs: %w[e2e/**/*.{ts,js,mjs} e2e-visual/**/*.{ts,js,mjs} spec/javascript/**/*.js app/javascript/**/*.test.js
                  playwright*.ts vitest.config.*], rules: JS_RULES, comment: '//' },
      { globs: %w[ios/**/*Tests*/**/*.swift], rules: SWIFT_RULES, comment: '//' },
      { globs: %w[.github/workflows/*.{yml,yaml} bin/* Gemfile package.json .rspec], rules: CONFIG_RULES, comment: '#' }
    ].freeze

    # Lines that mention a rule's words without doing the thing.
    EXEMPT = {
      # SimpleCov's own `skip` (a coverage filter), not an RSpec skip.
      'spec/spec_helper.rb' => [%r{^\s*skip 'spec/rails_helper\.rb'}],
      # These files describe the patterns they look for.
      'spec/test_reliability/hygiene_spec.rb' => [/./],
      # Source text handed to a cop under test, not a skipped example.
      'spec/lib/rubocop/cop/spot2fish/rails_env_test_spec.rb' => [/^\s*skip if Rails\.env == 'test'$/],
      'bin/test-hygiene' => [/./],
      'bin/flake-detect' => [/--retries=0/]
    }.freeze

    TAG_FORMATS = {
      'test-off' => /test-off:\s*\S.*?\|\s*tracking:\s*\S/m
    }.freeze

    class << self
      def cli(root: Dir.pwd, out: $stdout)
        offenses = scan(root)
        if offenses.empty?
          out.puts 'test hygiene: clean (no focused or unexplained switched-off tests, sleeps, retries or fixed order)'
          return 0
        end

        out.puts "test hygiene: #{offenses.size} problem(s)", ''
        offenses.each { |offense| out.puts offense, '' }
        out.puts 'Rules: docs/test_reliability.md'
        1
      end

      def scan(root)
        SCOPES.flat_map do |scope|
          files(root, scope[:globs]).flat_map do |path|
            scan_text(path, File.read(File.join(root, path)), scope[:rules], scope[:comment])
          end
        end
      end

      def scan_text(path, text, rules, comment)
        lines = text.lines
        lines.each_with_index.filter_map do |line, index|
          next if comment_only?(line, comment) || exempt?(path, line)

          rule = rules.find { |candidate| candidate.pattern.match?(code_part(line, comment)) }
          next unless rule
          next if justified?(rule, lines, index, comment)

          Offense.new(path, index + 1, rule.name, line, rule.hint)
        end
      end

      private

      def files(root, globs)
        globs.flat_map { |glob| Dir.glob(glob, base: root) }
             .select { |path| File.file?(File.join(root, path)) }
             .reject { |path| path.include?('node_modules/') }
             .uniq.sort
      end

      def comment_only?(line, comment) = line.lstrip.start_with?(comment)

      def exempt?(path, line) = EXEMPT.fetch(path, []).any? { |pattern| pattern.match?(line) }

      # The line without its trailing comment (a `#` or `//` after whitespace)
      # and with its string literals emptied, so a rule never fires on words in
      # a comment, a test name or a message.
      def code_part(line, comment)
        line.sub(/\s#{Regexp.escape(comment)}\s.*$/, '')
            .gsub(/'(?:\\.|[^'\\])*'/, "''")
            .gsub(/"(?:\\.|[^"\\])*"/, '""')
            .gsub(/`(?:\\.|[^`\\])*`/, '``')
      end

      def justified?(rule, lines, index, comment)
        return false unless rule.tag

        format = TAG_FORMATS.fetch(rule.tag) { /#{Regexp.escape(rule.tag)}:\s*\S/ }
        format.match?(comment_near(lines, index, comment))
      end

      # The trailing comment on the line plus the comment block directly above.
      def comment_near(lines, index, comment)
        marker = Regexp.escape(comment)
        above = []
        cursor = index - 1
        while cursor >= 0 && lines[cursor].lstrip.start_with?(comment)
          above.unshift(lines[cursor].sub(/^\s*#{marker}\s?/, '').strip)
          cursor -= 1
        end
        trailing = lines[index][/\s#{marker}\s(.*)$/, 1].to_s
        [*above, trailing].join(' ')
      end
    end
  end
end
