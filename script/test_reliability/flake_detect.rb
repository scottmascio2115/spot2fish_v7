# frozen_string_literal: true

require 'json'
require 'fileutils'
require 'optparse'
require 'shellwords'
require 'time'
require_relative '../../spec/support/suite_clock'

# Flake detection: runs the same tests several times and compares the runs. A
# test that fails in some runs and passes in others is flaky; it is reported
# with the seed (and clock, and time zone) of every run it failed in, and the
# command exits 1. A test that fails in every run is reported too: it is
# broken, not flaky, and the run fails just the same.
#
#   bin/flake-detect rspec --name non-system --runs 5 \
#     --clocks real,utc-midnight,month-end --zones UTC,Pacific/Kiritimati \
#     -- --exclude-pattern "spec/system/**/*_spec.rb"
#   bin/flake-detect playwright --repeat-each 2
#
# Run nightly by .github/workflows/flake-detection.yml. Plain Ruby, no Rails
# boot. Rules and background: docs/test_reliability.md.
module TestReliability
  module FlakeDetect
    OUT_DIR = 'tmp/flake-detect'

    RSPEC_STATUS = { 'passed' => :passed, 'failed' => :failed }.freeze
    PLAYWRIGHT_STATUS = { 'passed' => :passed, 'failed' => :failed, 'timedOut' => :failed,
                          'interrupted' => :failed }.freeze

    # One run of a test command, and what each test did in it.
    #   label     what distinguishes this run ("seed 4711, clock ..., TZ ...")
    #   command   the exact command that repeats it
    #   outcomes  { test id => { title:, status: :passed/:failed, message: } }
    #   error     set when the run itself broke (crash, error outside examples)
    Run = Struct.new(:label, :command, :outcomes, :error, keyword_init: true)

    Finding = Struct.new(:kind, :title, :failed_runs, :total_runs, :message, keyword_init: true)

    class << self
      def cli(argv, out: $stdout)
        mode = argv.shift
        runs = case mode
               when 'rspec' then rspec_runs(argv, out)
               when 'playwright' then playwright_runs(argv, out)
               else
                 warn 'usage: bin/flake-detect rspec|playwright [options] [-- test arguments]'
                 return 2
               end
        report(runs, out:)
      end

      # Compares the runs. Returns the findings, flaky tests first.
      def findings(runs)
        ids = runs.flat_map { |run| run.outcomes.keys }.uniq
        found = ids.filter_map do |id|
          seen = runs.select { |run| run.outcomes.key?(id) }
          failed = seen.select { |run| run.outcomes[id][:status] == :failed }
          next if failed.empty?

          Finding.new(kind: failed.size < seen.size ? :flaky : :broken, title: seen.first.outcomes[id][:title],
                      failed_runs: failed, total_runs: seen.size, message: failed.first.outcomes[id][:message])
        end
        found.sort_by { |finding| [finding.kind == :flaky ? 0 : 1, finding.title] }
      end

      def report(runs, out: $stdout)
        found = findings(runs)
        errored = runs.select(&:error)
        text = markdown(runs, found, errored)
        out.puts '', text
        summary = ENV.fetch('GITHUB_STEP_SUMMARY', nil)
        File.write(summary, "#{text}\n", mode: 'a') if summary && !summary.empty?
        found.empty? && errored.empty? ? 0 : 1
      end

      def markdown(runs, found, errored)
        lines = ["### Flake detection: #{runs.size} run(s)", '']
        runs.each { |run| lines << "- #{run.label}: #{run_result(run)}" }
        lines << ''
        if found.empty? && errored.empty?
          lines << 'Every test gave the same result in every run.'
          return lines.join("\n")
        end

        section(lines, 'Flaky: failed in some runs, passed in others', found.select { |f| f.kind == :flaky })
        section(lines, 'Broken: failed in every run', found.select { |f| f.kind == :broken })
        errored.each { |run| lines.push("**Run broke outside any test** (#{run.label}): #{run.error}", '') }
        lines << 'What to do with this: docs/test_reliability.md'
        lines.join("\n")
      end

      # ---- RSpec ----------------------------------------------------------

      def rspec_runs(argv, out)
        options = { name: 'rspec', runs: 3, clocks: ['real'], zones: [nil] }
        rest = OptionParser.new do |parser|
          parser.on('--name NAME') { |value| options[:name] = value }
          parser.on('--runs N', Integer) { |value| options[:runs] = value }
          parser.on('--clocks LIST') { |value| options[:clocks] = value.split(',') }
          parser.on('--zones LIST') { |value| options[:zones] = value.split(',') }
        end.parse(argv)

        FileUtils.mkdir_p(OUT_DIR)
        seeds = distinct_seeds(options[:runs])
        Array.new(options[:runs]) do |index|
          condition = { name: options[:name], number: index + 1, seed: seeds[index],
                        clock: options[:clocks][index % options[:clocks].size],
                        zone: options[:zones][index % options[:zones].size] }
          rspec_run(condition, rest, out)
        end
      end

      def distinct_seeds(count)
        seeds = []
        seeds |= [rand(1..65_535)] while seeds.size < count
        seeds
      end

      # condition: { name:, number:, seed:, clock:, zone: }
      def rspec_run(condition, arguments, out)
        seed, clock, zone = condition.values_at(:seed, :clock, :zone)
        env = {}
        # A named moment is resolved here, once, so the reproduce line carries
        # the exact starting time and not "the next midnight after you read this".
        env['SPEC_CLOCK'] = SuiteClock.resolve(clock, Time.now.utc).iso8601 unless clock.nil? || clock == 'real'
        env['TZ'] = zone if zone
        json = File.join(OUT_DIR, "#{condition[:name]}-#{condition[:number]}.json")
        FileUtils.rm_f(json)
        shown = [*env.map { |key, value| "#{key}=#{value.shellescape}" }, 'bundle exec rspec',
                 *arguments.map(&:shellescape), "--seed #{seed}"].join(' ')
        label = ["run #{condition[:number]}", "seed #{seed}"]
        label << "clock #{clock} (#{env['SPEC_CLOCK']})" if env['SPEC_CLOCK']
        label << "TZ #{zone}" if zone
        label = label.join(', ')

        out.puts '', "=== #{label}", "    #{shown}"
        system(env, 'bundle', 'exec', 'rspec', *arguments, '--seed', seed.to_s,
               '--format', 'progress', '--format', 'json', '--out', json)
        rspec_result(label, shown, json, Process.last_status.exitstatus)
      end

      def rspec_result(label, command, json, exit_status)
        unless File.size?(json)
          return Run.new(label:, command:, outcomes: {},
                         error: "rspec exited #{exit_status} without writing its results")
        end

        data = JSON.parse(File.read(json))
        outcomes = data.fetch('examples').each_with_object({}) do |example, all|
          status = RSPEC_STATUS[example['status']]
          next unless status

          all[example.fetch('id')] = { title: "#{example['full_description']} (`#{example['id']}`)", status:,
                                       message: first_line(example.dig('exception', 'message')) }
        end
        outside = data.dig('summary', 'errors_outside_of_examples_count').to_i
        error = if outside.positive?
                  "#{outside} error(s) outside of examples: see the log of this run"
                elsif exit_status != 0 && outcomes.values.none? { |outcome| outcome[:status] == :failed }
                  "rspec exited #{exit_status} with no failed example: see the log of this run"
                end
        Run.new(label:, command:, outcomes:, error:)
      end

      # ---- Playwright -----------------------------------------------------

      # One Playwright invocation with --repeat-each: every repetition of a
      # test is treated as its own run of that test. Retries are forced off.
      def playwright_runs(argv, out)
        repeat = 2
        parser = OptionParser.new
        parser.on('--repeat-each N', Integer) { |value| repeat = value }
        rest = parser.parse(argv)

        FileUtils.mkdir_p(OUT_DIR)
        json = File.join(OUT_DIR, 'playwright.json')
        FileUtils.rm_f(json)
        command = ['npx', 'playwright', 'test', '--repeat-each', repeat.to_s, '--retries=0', '--reporter=list,json',
                   *rest]
        out.puts '', "=== #{command.shelljoin}"
        system({ 'PLAYWRIGHT_JSON_OUTPUT_NAME' => json }, *command)
        playwright_result(json, repeat, command.shelljoin, Process.last_status.exitstatus)
      end

      def playwright_result(json, repeat, command, exit_status)
        runs = Array.new(repeat) do |index|
          Run.new(label: "repetition #{index + 1} of #{repeat}", command:, outcomes: {})
        end
        unless File.size?(json)
          runs.first.error = "playwright exited #{exit_status} without writing its results"
          return runs
        end

        data = JSON.parse(File.read(json))
        seen = Hash.new(0)
        each_playwright_test(data.fetch('suites', [])) do |title, test|
          id = "#{test['projectName']} › #{title}"
          index = repetition_index(test, seen, id)
          attempt = test.fetch('results', []).last
          status = PLAYWRIGHT_STATUS[attempt&.fetch('status', nil)]
          next unless status && runs[index]

          runs[index].outcomes[id] = { title: id, status:, message: first_line(attempt.dig('error', 'message')) }
        end
        global = data.fetch('errors', []).filter_map { |error| first_line(error['message']) }
        runs.first.error = "errors outside any test: #{global.join('; ')}" if global.any?
        if runs.first.error.nil? && exit_status != 0 && runs.none? { |run| failed?(run) }
          runs.first.error = "playwright exited #{exit_status} with no failed test: see the log"
        end
        runs
      end

      # Playwright's JSON report does not say which repetition a test entry
      # belongs to (no repeatEachIndex): with --repeat-each N it lists the same
      # project and title N times, in repetition order. So the Nth entry of a
      # test is its Nth repetition. An explicit repeatEachIndex, if a future
      # Playwright writes one, wins.
      def repetition_index(test, seen, id)
        index = seen[id]
        seen[id] += 1
        test.key?('repeatEachIndex') ? test['repeatEachIndex'].to_i : index
      end

      def each_playwright_test(suites, path = [], &)
        suites.each do |suite|
          here = path + [suite['title']].reject { |title| title.nil? || title.empty? }
          suite.fetch('specs', []).each do |spec|
            title = (here + [spec['title']]).join(' › ')
            spec.fetch('tests', []).each { |test| yield(title, test) }
          end
          each_playwright_test(suite.fetch('suites', []), here, &)
        end
      end

      private

      def failed?(run) = run.outcomes.values.any? { |outcome| outcome[:status] == :failed }

      def run_result(run)
        return "broke (#{run.error})" if run.error

        failures = run.outcomes.values.count { |outcome| outcome[:status] == :failed }
        "#{run.outcomes.size} tests, #{failures} failed"
      end

      def section(lines, heading, found)
        return if found.empty?

        lines.push("#### #{heading}", '')
        found.each do |finding|
          lines << "- **#{finding.title}**: failed in #{finding.failed_runs.size} of #{finding.total_runs} runs"
          lines << "  - first failure: `#{finding.message}`" if finding.message
          finding.failed_runs.each { |run| lines << "  - #{run.label}: `#{run.command}`" }
        end
        lines << ''
      end

      # ANSI colour codes stripped, so the text reads the same in a summary.
      def first_line(message)
        line = message.to_s.gsub(/\e\[[0-9;]*m/, '').lines.map(&:strip).reject(&:empty?).first
        line && line[0, 300]
      end
    end
  end
end
