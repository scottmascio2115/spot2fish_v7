# frozen_string_literal: true

require 'fileutils'
require 'json'
require 'open3'
require 'optparse'
require 'uri'
require_relative 'mutation'

module AgentLoop
  module Mutation
    # Runs the mutants (bin/mutation-test). Each of `jobs` workers gets its own
    # copy of the app under tmp/mutation/ and its own database, so mutants run
    # in parallel without ever touching the working tree. Bounded in time: at
    # `budget` seconds no new mutant starts and the run fails as unfinished.
    class Runner
      WORKER = File.expand_path('mutation_worker.rb', __dir__)
      # Not needed to run the specs; left out of the copies to keep them small.
      # work/announcements/ stays: /admin reads the posts in it (voice.rb).
      SKIPPED = %r{\A(?:ios|e2e|docs|work(?!/announcements/)|\.claude|\.github|
                      node_modules|vendor/bundle|tmp|log|coverage)/}x
      # Git-ignored, but the app or its specs need them: linked, not copied.
      LINKED = %w[node_modules config/master.key].freeze
      LINKED_CONTENTS = %w[app/assets/builds].freeze

      Job = Struct.new(:subject, :mutant, :source, keyword_init: true)

      # shard: [index, of], both 1-based, to run every `of`-th mutant only (CI
      # splits the run over parallel jobs so each stays inside its time limit).
      def initialize(subjects:, root: Dir.pwd, jobs: 4, budget: 780, mutant: nil, shard: nil, log: $stderr) # rubocop:disable Metrics/ParameterLists -- all keywords, defaulted to match the command-line options
        @subjects = subjects
        @root = root
        @jobs = jobs
        @budget = budget
        @only_mutant = mutant
        @shard = shard
        @log = log
        @started = now
        @outcomes = []
        @lock = Mutex.new
      end

      def call
        queue, stale = plan
        @queue_subjects = queue.map(&:subject).uniq
        total = queue.size
        workers = Array.new(total.clamp(1, [@jobs, 1].max)) { |index| Worker.new(self, index) }
        workers.each(&:start)
        baselines = baseline(workers)
        unfinished = run(workers, queue, baselines)
        Report.new(ordered(@outcomes + stale), unfinished:, notes: notes(total, workers.size))
      ensure
        workers&.each(&:stop)
      end

      attr_reader :root

      def subject_files = @subjects.map(&:file)

      def say(text) = @lock.synchronize { @log.puts(text) }

      private

      def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      # Every mutant of every subject, plus the equivalent-list entries that
      # name a mutant which no longer exists.
      def plan
        stale = []
        queue = @subjects.flat_map do |subject|
          source = File.read(File.join(@root, subject.file))
          mutants = subject.mutants(source)
          (subject.equivalent.keys - mutants.map(&:id)).each do |id|
            stale << Outcome.new(subject:, mutant_id: id, line: 0, status: :stale, reason: 'no such mutant any more')
          end
          mutants = mutants.select { |mutant| named?(mutant) } if @only_mutant
          mutants.map { |mutant| Job.new(subject:, mutant:, source: mutant.apply(source)) }
        end
        if @only_mutant && queue.empty?
          raise ArgumentError,
                "no mutant with the id #{@only_mutant.inspect} (see --list)"
        end

        [in_shard(queue), @only_mutant ? [] : stale]
      end

      # `--mutant` takes the id as `--list` prints it, or as the report's
      # survivor list shows it (backticks written as single quotes).
      def named?(mutant)
        [mutant.id, mutant.id.tr('`', "'")].include?(@only_mutant)
      end

      # Every mutant lands in exactly one shard; neighbours (the mutants of one
      # method, which cost about the same) are spread across them.
      def in_shard(queue)
        return queue unless @shard

        index, of = @shard
        queue.each_slice(of).filter_map { |slice| slice[index - 1] }
      end

      # The specs must pass against the untouched file, or every mutant would
      # look killed. Also times them, to set each mutant's timeout.
      def baseline(workers)
        pending = @queue_subjects.dup
        times = {}
        workers.map do |worker|
          Thread.new do
            while (subject = @lock.synchronize { pending.shift })
              result = worker.run(id: "baseline #{subject.file}", file: subject.file, source: nil,
                                  specs: subject.specs, timeout: 600)
              unless result['status'] == 'passed'
                raise "#{subject.file}: #{result['status']} without any mutation:\n#{result['log']}"
              end

              say format('baseline %<file>s: %<seconds>.1fs', file: subject.file, seconds: result['seconds'])
              @lock.synchronize { times[subject] = result['seconds'] }
            end
          end
        end.each(&:join)
        times
      end

      def run(workers, queue, baselines)
        deadline = @started + @budget
        workers.map do |worker|
          Thread.new do
            while now < deadline && (job = @lock.synchronize { queue.shift })
              baseline = baselines.fetch(job.subject)
              record(job, worker.run(id: job.mutant.id, file: job.subject.file, source: job.source,
                                     specs: job.subject.specs, timeout: [baseline * 4, baseline + 30].max))
            end
          end
        end.each(&:join)
        queue.size
      end

      def record(job, result)
        if result['status'] == 'preloaded'
          raise "#{job.subject.file} was loaded before the fork; mutants cannot be applied"
        end

        survived = result['status'] == 'passed'
        reason = job.subject.equivalent[job.mutant.id]
        status = if reason then survived ? :equivalent : :stale
                 elsif survived then :survived
                 else result['status'] == 'timeout' ? :timeout : :killed
                 end
        reason = 'a spec kills this mutant now' if status == :stale
        detail = { status:, seconds: result['seconds'], file: job.subject.file, line: job.mutant.line,
                   id: job.mutant.id }
        say format('%<status>-10s %<seconds>5.1fs %<file>s:%<line>d %<id>s', detail)
        @lock.synchronize do
          @outcomes << Outcome.new(subject: job.subject, mutant_id: job.mutant.id, line: job.mutant.line, status:,
                                   reason:)
        end
      end

      def ordered(outcomes)
        outcomes.sort_by { |outcome| [@subjects.index(outcome.subject), outcome.line, outcome.mutant_id] }
      end

      def notes(count, workers)
        part = @shard ? format(' (part %<index>d of %<of>d)', index: @shard[0], of: @shard[1]) : ''
        seconds = now - @started
        text = '%<count>d mutants%<part>s, %<workers>d workers, %<seconds>d seconds.'
        [format(text, count:, part:, workers:, seconds:), '']
      end
    end

    # A private copy of the app, a private database and the long-lived worker
    # process that runs jobs in it.
    class Worker
      def initialize(runner, index)
        @runner = runner
        @index = index
        @dir = File.join(runner.root, 'tmp', 'mutation', "sandbox-#{index}")
        @database = "spot2fish_mutation_#{index}"
      end

      def start
        copy
        rails('db:drop', 'db:create', 'db:schema:load')
        files = @runner.subject_files
        @cold = Child.new(env, @dir, 'cold', files)
        @warm = Child.new(env, @dir, 'warm', files)
        @preloaded = @warm.ready.fetch('loaded')
        @cold.ready
      end

      # A file the warm process already loaded can only be mutated in the cold
      # one, where the fork boots the app itself.
      def run(job)
        (@preloaded.include?(job.fetch(:file)) ? @cold : @warm).run(job)
      end

      def stop
        [@cold, @warm].compact.each(&:stop)
        rails('db:drop') if File.directory?(@dir)
        FileUtils.rm_rf(@dir)
      rescue StandardError => e
        @runner.say("worker #{@index}: cleanup failed: #{e.message}")
      end

      # One mutation_worker.rb process and its pipes.
      class Child
        def initialize(env, dir, mode, files)
          @mode = mode
          @stdin, @stdout, @wait = Open3.popen2(env, 'ruby', Runner::WORKER, mode, *files, chdir: dir)
        end

        def ready = read

        def run(job)
          @stdin.puts(JSON.generate(job))
          @stdin.flush
          read
        end

        def stop
          @stdin.close
          @wait.value
        end

        private

        def read
          line = @stdout.gets or raise "the #{@mode} mutation worker died; see the output above"
          JSON.parse(line)
        end
      end

      private

      def copy
        FileUtils.rm_rf(@dir)
        files, status = Open3.capture2('git', '-C', @runner.root, 'ls-files', '-co', '--exclude-standard', '-z')
        raise 'git ls-files failed' unless status.success?

        files.split("\0").each do |path|
          source = File.join(@runner.root, path)
          next if Runner::SKIPPED.match?(path) || !File.file?(source)

          FileUtils.mkdir_p(File.dirname(File.join(@dir, path)))
          FileUtils.cp(source, File.join(@dir, path), preserve: true)
        end
        link
      end

      def link
        %w[tmp log].each { |dir| FileUtils.mkdir_p(File.join(@dir, dir)) }
        Runner::LINKED.each { |path| symlink(path) }
        Runner::LINKED_CONTENTS.each do |dir|
          Dir.children(File.join(@runner.root, dir)).each { |name| symlink(File.join(dir, name)) }
        end
      end

      def symlink(path)
        source = File.join(@runner.root, path)
        target = File.join(@dir, path)
        return if !File.exist?(source) || File.exist?(target)

        FileUtils.mkdir_p(File.dirname(target))
        File.symlink(source, target)
      end

      # Gems resolve through the real checkout's Gemfile (and its bundler
      # settings); everything else, the database included, is this worker's own.
      def env
        base = { 'RAILS_ENV' => 'test', 'BUNDLE_GEMFILE' => File.join(@runner.root, 'Gemfile'),
                 'TEST_DATABASE_NAME' => @database, 'COVERAGE_COMMAND_NAME' => "mutation #{@index}" }
        url = ENV.fetch('DATABASE_URL', nil)
        url ? base.merge('DATABASE_URL' => URI(url).tap { |uri| uri.path = "/#{@database}" }.to_s) : base
      end

      def rails(*tasks)
        out, status = Open3.capture2e(env, 'bin/rails', *tasks, chdir: @dir)
        raise "worker #{@index}: rails #{tasks.join(' ')} failed:\n#{out}" unless status.success?
      end
    end

    module_function

    def cli(argv, out: $stdout, err: $stderr)
      options = { config: 'config/mutation.yml', jobs: 4, budget: 780, subjects: [], mutant: nil, shard: nil,
                  list: false, unlisted: false, try: nil, specs: [] }
      parser(options).parse!(argv)
      subjects = Config.load(options[:config])
      return unlisted(subjects, out) if options[:unlisted]

      subjects = chosen(subjects, options)
      return list(subjects, out) if options[:list]

      report = Runner.new(subjects:, log: err, **options.slice(:jobs, :budget, :mutant, :shard)).call
      out.puts report.to_markdown
      report.failed? ? 1 : 0
    rescue ArgumentError, Errno::ENOENT, RuntimeError => e # OptionParser errors are RuntimeErrors
      err.puts "mutation-test: #{e.message}"
      2
    end

    def chosen(subjects, options)
      return [tried(subjects, options)] if options[:try]

      picked = subjects
      picked = subjects.select { |s| options[:subjects].include?(s.file) } if options[:subjects].any?
      raise ArgumentError, 'no such subject in the config' if picked.empty?

      picked
    end

    # A file that is not in the config, mutated against the named specs, so its
    # survivors are known before it is added.
    def tried(subjects, options)
      file = options[:try]
      raise ArgumentError, "#{file} is not a file of this repository" unless repository_file?(file)
      raise ArgumentError, "#{file} is already in config: use --subject" if subjects.any? { |s| s.file == file }
      raise ArgumentError, '--try needs at least one --spec' if options[:specs].empty?

      Subject.new(name: file, file:, specs: options[:specs], only: [], equivalent: {})
    end

    # Listed by git under exactly this name: the worker writes the mutants to
    # this path in its copy, so `..` or a linked file could reach a real one.
    def repository_file?(file)
      files, status = Open3.capture2('git', 'ls-files', '-co', '--exclude-standard', '-z')
      raise 'git ls-files failed' unless status.success?

      files.split("\0").include?(file) && File.file?(file) && !File.symlink?(file)
    end

    # The critical files (spec/coverage/floor.rb) no subject covers yet: what
    # the weekly mutation-tester agent picks from.
    def unlisted(subjects, out)
      require_relative '../../spec/coverage/floor'
      out.puts CoverageFloor::CRITICAL_FILES.keys - subjects.map(&:file)
      0
    end

    def list(subjects, out)
      subjects.each do |subject|
        subject.mutants(File.read(subject.file)).each do |mutant|
          out.puts "#{subject.file}:#{mutant.line} #{mutant.id}"
        end
      end
      0
    end

    def parser(options)
      OptionParser.new do |opts|
        opts.banner = 'usage: bin/mutation-test [--subject FILE ... | --try FILE --spec FILE ...] ' \
                      '[--mutant ID] [--shard K/N] [--unlisted] [--jobs N] [--budget SECONDS] [--list]'
        opts.on('--subject FILE', 'only this file from config/mutation.yml (repeatable)') do |v|
          options[:subjects] << v
        end
        opts.on('--try FILE', 'a file that is not in the config, with --spec') { |v| options[:try] = v }
        opts.on('--spec FILE', 'a spec that must kill the mutants of --try (repeatable)') { |v| options[:specs] << v }
        opts.on('--unlisted', 'print the critical files that are not in the config') { options[:unlisted] = true }
        opts.on('--mutant ID', 'only the mutant with this id') { |v| options[:mutant] = v }
        opts.on('--shard K/N', %r{\A([1-9]\d*)/([1-9]\d*)\z}, 'run the K-th of N equal parts') do |_, index, of|
          raise OptionParser::InvalidArgument, 'K must be between 1 and N' if index.to_i > of.to_i

          options[:shard] = [index.to_i, of.to_i]
        end
        opts.on('--jobs N', Integer, 'parallel workers (default 4)') { |v| options[:jobs] = v }
        opts.on('--budget SECONDS', Integer, 'stop starting mutants after this long (default 780)') do |v|
          options[:budget] = v
        end
        opts.on('--config FILE', 'default config/mutation.yml') { |v| options[:config] = v }
        opts.on('--list', 'print the mutants and exit') { options[:list] = true }
      end
    end
  end
end
