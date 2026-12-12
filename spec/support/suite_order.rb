# frozen_string_literal: true

require 'shellwords'

# Random example order, on every run, with the seed in the log and the exact
# command to repeat a failing run printed under the failures.
#
# Why: a suite that always runs in file order hides order dependence (state one
# example leaks into the next) until an unrelated change moves a file. Random
# order finds the leak early, and the seed makes the run repeatable. See
# docs/test_reliability.md.
#
# Loaded from spec_helper.rb, so it applies to every run, with or without Rails.
module SuiteOrder
  # RSpec has not consumed the command line yet when spec_helper loads.
  ARGV_AT_LOAD = ARGV.dup.freeze

  # Environment that changes what a run does, so it belongs in the command.
  REPRODUCE_ENV = %w[TZ SPEC_CLOCK].freeze

  # Flags the reproduce line sets itself, and the values that switch a flag off.
  OWN_FLAGS = %w[--seed --order].freeze
  OFF_VALUES = ['', '0', 'false'].freeze

  class << self
    # `--order defined` on the command line, in `.rspec-local` or in `~/.rspec`
    # wins over `config.order` without a word. Refuse to run that way.
    def enforce_random!(config)
      return if config.ordering_registry.fetch(:global).is_a?(RSpec::Core::Ordering::Random)

      message = 'RSpec is not running in random order: `--order defined` was passed on the command ' \
                'line or sits in .rspec, .rspec-local or ~/.rspec. This suite only runs in random ' \
                'order (docs/test_reliability.md); to repeat a particular order, pass its --seed.'
      raise message if flag?('CI') || !flag?('ALLOW_DEFINED_ORDER')

      warn "WARNING: #{message} Continuing because ALLOW_DEFINED_ORDER is set."
    end

    # An environment switch, without ActiveSupport (spec_helper runs without Rails).
    def flag?(name)
      OFF_VALUES.none?(ENV.fetch(name, '').downcase)
    end

    # The arguments this run was started with, minus the ones the reproduce
    # line sets itself.
    def run_arguments(argv = ARGV_AT_LOAD)
      argv.each_with_index.reject do |arg, index|
        own = OWN_FLAGS.include?(arg) || arg.start_with?('--seed=', '--order=') || arg == '--bisect'
        own || (index.positive? && OWN_FLAGS.include?(argv[index - 1]))
      end.map(&:first)
    end

    def reproduce_command(seed, argv: ARGV_AT_LOAD, env: ENV, clock: nil)
      settings = REPRODUCE_ENV.filter_map do |name|
        value = name == 'SPEC_CLOCK' ? clock : env[name]
        "#{name}=#{value.shellescape}" unless value.to_s.empty?
      end
      [*settings, 'bundle exec rspec', *run_arguments(argv).map(&:shellescape), "--seed #{seed}"].join(' ')
    end
  end

  # Prints, after a run with failures, how to get the same run again.
  class ReproduceHint
    def initialize(config, output: $stdout)
      @config = config
      @output = output
    end

    def dump_summary(summary)
      return if summary.failed_examples.empty? && summary.errors_outside_of_examples_count.zero?

      command = SuiteOrder.reproduce_command(@config.seed, clock: suite_clock_start)
      @output.puts hint(command)
      write_step_summary(command, summary)
    end

    private

    def hint(command)
      ['',
       "Reproduce this run (same files, same order, seed #{@config.seed}):",
       "  #{command}",
       'Find the smallest set of examples that still fails (order dependence):',
       "  #{command} --bisect",
       'How to read a CI failure: docs/test_reliability.md',
       '']
    end

    def suite_clock_start
      defined?(SuiteClock) && SuiteClock.active? ? SuiteClock.started_at.utc.iso8601 : nil
    end

    # The GitHub job summary: the first thing a reader of a red run sees.
    def write_step_summary(command, summary)
      path = ENV.fetch('GITHUB_STEP_SUMMARY', nil)
      return if path.to_s.empty?

      File.open(path, 'a') do |file|
        file.puts "### RSpec failed (seed #{@config.seed})", ''
        summary.failed_examples.first(50).each { |example| file.puts "- `#{example.id}` #{example.full_description}" }
        file.puts '', 'Reproduce this run:', '', '```', command, '```', ''
      end
    end
  end
end

RSpec.configure do |config|
  config.order = :random
  # Seeds Ruby's own randomness (`rand`, `shuffle`, `sample`) from the RSpec
  # seed, so a failing run repeats down to the random values it drew.
  Kernel.srand config.seed

  config.before(:suite) { SuiteOrder.enforce_random!(config) }
  config.reporter.register_listener(SuiteOrder::ReproduceHint.new(config), :dump_summary)
end
