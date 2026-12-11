# frozen_string_literal: true

require 'time'
require_relative 'workflows'
require_relative 'github_api'
require_relative 'unacquired'

module Ci
  # The `CI gate` check (.github/workflows/ci-gate.yml): one verdict for a
  # commit, made from every other workflow's result. docs/ci.md explains how to
  # read it.
  #
  # Green only when
  #   * every workflow whose triggers and path filters select this change has
  #     a run for this commit, and that run concluded `success`;
  #   * every other workflow run for this commit and event concluded `success`;
  #   * no check from outside GitHub Actions failed.
  # Red when a run failed, was cancelled, timed out, was skipped outright, or
  # is missing although it should have started. A workflow whose path filter
  # excludes the change is listed as "not applicable": it is neither waited
  # for nor counted as a pass.
  #
  # It only reads (actions/checks/pull-requests: read), and it never decides
  # from an absence of data: an API error keeps it waiting until its deadline,
  # and the deadline is a failure.
  class Gate
    Row = Struct.new(:name, :path, :state, :detail, :url, keyword_init: true)
    Poll = Struct.new(:elapsed, :now, :jobs_for, keyword_init: true)

    PASSED = :passed
    FAILED = :failed
    PENDING = :pending
    NOT_APPLICABLE = :not_applicable

    SELF_PATH = '.github/workflows/ci-gate.yml'

    DEFAULTS = {
      appear_grace: 600,  # seconds an expected run may take to show up
      settle: 90,         # never conclude earlier than this after starting
      requeue_grace: 420, # wait for the requeue of a job no runner picked up
      stale_slack: 60     # a run this much older than the gate's is a previous event's
    }.freeze

    # workflows:     every Ci::Workflow in the checkout
    # event:         'pull_request' or 'push' (which runs count)
    # branch:        the pull request's base branch, or the pushed branch
    # changed_files: file paths, or nil when they could not be determined
    # options:       self_path (the gate's own workflow file, which it must not
    #                wait for), gate_created_at (when this gate's run was created; nil when
    #                run by hand) and overrides for DEFAULTS
    def initialize(workflows:, event:, branch:, changed_files:, **options)
      @self_path = options.delete(:self_path) || SELF_PATH
      @workflows = workflows.reject { |w| w.path == @self_path }
      @event = event
      @branch = branch
      @changed_files = changed_files
      @gate_created_at = options.delete(:gate_created_at)
      @timing = DEFAULTS.merge(options)
    end

    def expected
      @expected ||= @workflows.select do |w|
        w.applies?(event: @event, branch: @branch, changed_files: @changed_files)
      end
    end

    # runs:        workflow runs for the commit (any event, any attempt state)
    # check_runs:  check runs for the commit
    # elapsed:     seconds since the gate started waiting
    # now:         Time, for the requeue grace
    # jobs_for:    ->(run) { jobs of that run's current attempt }
    def evaluate(runs:, check_runs:, elapsed:, now: Time.now, jobs_for: ->(_run) { [] })
      poll = Poll.new(elapsed: elapsed, now: now, jobs_for: jobs_for)
      latest = latest_runs(runs)
      rows = @workflows.map { |w| workflow_row(w, latest.delete(w.path), poll) }
      rows += latest.map { |path, run| run_row(run['name'] || path, path, run, poll) }
      rows += foreign_rows(check_runs)
      rows << Row.new(name: '(settling)', state: PENDING, detail: 'waiting for late runs to appear') if
        elapsed < @timing[:settle] && rows.none? { |r| r.state == PENDING }
      rows
    end

    def self.verdict(rows)
      # One failure is final, so the gate goes red without waiting for the rest.
      return FAILED if rows.any? { |r| r.state == FAILED }
      return PENDING if rows.any? { |r| r.state == PENDING }
      # Nothing to stand on is not a pass.
      return FAILED if rows.none? { |r| r.state == PASSED }

      PASSED
    end

    private

    # The newest run of each workflow file for this event. Runs of the gate
    # itself are dropped; so are other events (a scheduled or manual run on
    # the same commit says nothing about this pull request or push).
    def latest_runs(runs)
      runs.select { |r| r['event'] == @event && r['path'] != @self_path }
          .group_by { |r| r['path'] }
          .transform_values { |list| list.max_by { |r| r['id'] } }
    end

    def workflow_row(workflow, run, poll)
      return run_row(workflow.name, workflow.path, run, poll) if run

      if !expected.include?(workflow)
        filtered = workflow.trigger?(@event)
        reason = filtered ? 'its path or branch filter excludes this change' : "does not run on #{@event}"
        Row.new(name: workflow.name, path: workflow.path, state: NOT_APPLICABLE, detail: reason)
      elsif poll.elapsed < @timing[:appear_grace]
        Row.new(name: workflow.name, path: workflow.path, state: PENDING, detail: 'expected, not started yet')
      else
        Row.new(name: workflow.name, path: workflow.path, state: FAILED,
                detail: "MISSING: should have run for this change but no run exists after #{@timing[:appear_grace]}s")
      end
    end

    def run_row(name, path, run, poll)
      row = Row.new(name: name, path: path, url: run['html_url'])
      attempt = "attempt #{run['run_attempt']}"

      if stale?(run) && poll.elapsed < @timing[:appear_grace]
        row.state = PENDING
        row.detail = 'only a run from an earlier event exists; waiting for this event\'s run'
      elsif run['status'] != 'completed'
        row.state = PENDING
        row.detail = "#{run['status']} (#{attempt})"
      elsif run['conclusion'] == 'success'
        row.state = PASSED
        row.detail = "success (#{attempt})"
      elsif awaiting_requeue?(run, poll)
        row.state = PENDING
        row.detail = 'no runner picked the job up; waiting for the automatic requeue'
      elsif run['conclusion'] == 'skipped'
        row.state = FAILED
        row.detail = 'SKIPPED: the workflow started but every job was skipped, so it proved nothing'
      else
        row.state = FAILED
        row.detail = "#{run['conclusion'].to_s.upcase} (#{attempt})"
      end
      row
    end

    def stale?(run)
      return false unless @gate_created_at && run['created_at']

      Time.parse(run['created_at']) < @gate_created_at - @timing[:stale_slack]
    end

    # requeue-unacquired.yml re-runs, once, a run whose jobs no runner ever
    # picked up. Give it time to do so instead of failing on attempt 1.
    def awaiting_requeue?(run, poll)
      return false unless run['conclusion'] == 'failure' && run['run_attempt'] == 1
      return false if poll.now - Time.parse(run['updated_at']) > @timing[:requeue_grace]

      Unacquired.match?(run, poll.jobs_for.call(run))
    end

    # Checks reported by anything other than GitHub Actions (Actions' own are
    # covered run by run above). Newest per name.
    def foreign_rows(check_runs)
      check_runs.reject { |c| c.dig('app', 'slug') == 'github-actions' }
                .group_by { |c| c['name'] }
                .map { |name, list| foreign_row(name, list.max_by { |c| c['id'] }) }
    end

    def foreign_row(name, check)
      row = Row.new(name: "#{name} (#{check.dig('app', 'slug') || 'external'})", url: check['html_url'])
      if check['status'] != 'completed'
        row.state = PENDING
        row.detail = check['status']
      elsif %w[success neutral skipped].include?(check['conclusion'])
        row.state = PASSED
        row.detail = check['conclusion']
      else
        row.state = FAILED
        row.detail = check['conclusion'].to_s.upcase
      end
      row
    end

    # Runs the gate against the GitHub API until it has a verdict or runs out
    # of time. Everything it needs comes from the environment (see ci-gate.yml).
    class Runner
      ORDER = [FAILED, PENDING, PASSED, NOT_APPLICABLE].freeze
      ICON = { PASSED => 'pass', FAILED => 'FAIL', PENDING => 'wait', NOT_APPLICABLE => 'n/a' }.freeze

      def initialize(env: ENV, api: nil, out: $stdout, clock: Time, sleeper: Kernel)
        @env = env
        @api = api || GithubApi.new(repo: env.fetch('GITHUB_REPOSITORY'))
        @out = out
        @clock = clock
        @sleeper = sleeper
        @timeout = Integer(env.fetch('GATE_TIMEOUT', '6600'))
        @poll = Integer(env.fetch('GATE_POLL', '60'))
        @jobs_cache = {}
      end

      def call
        target = resolve_target
        gate = build_gate(target)
        @out.puts "CI gate for #{target[:sha]} (#{target[:event]} on #{target[:branch]})"
        @out.puts "Changed files: #{target[:files] ? target[:files].size : 'unknown (every workflow is expected)'}"
        @out.puts "Expected workflows: #{gate.expected.map(&:name).join(', ')}"

        rows, state = wait(gate, target[:sha])
        report(rows, state, target)
        state == PASSED
      end

      private

      def resolve_target
        if (number = @env['GATE_PR'].to_s) != ''
          pull = @api.pull(number)
          { event: 'pull_request', sha: pull.dig('head', 'sha'), branch: pull.dig('base', 'ref'),
            files: @api.pull_files(number), manual: true }
        elsif @env['GITHUB_EVENT_NAME'] == 'pull_request'
          { event: 'pull_request', sha: @env.fetch('GATE_HEAD_SHA'), branch: @env.fetch('GATE_BASE_REF'),
            files: @api.pull_files(@env.fetch('GATE_PR_NUMBER')) }
        else
          sha = @env.fetch('GITHUB_SHA')
          before = @env['GATE_BEFORE'].to_s
          # A push with no usable "before" (a new or force-pushed branch): the
          # file list is unknown, so every workflow is expected.
          files = before.match?(/\A0*\z/) ? nil : @api.compare_files(before, sha)
          { event: 'push', sha: sha, branch: @env.fetch('GITHUB_REF_NAME'), files: files }
        end
      end

      def build_gate(target)
        Gate.new(workflows: Workflow.all, event: target[:event], branch: target[:branch],
                 changed_files: target[:files], self_path: self_path,
                 gate_created_at: target[:manual] ? nil : gate_created_at(target[:sha]))
      end

      # "owner/repo/.github/workflows/ci-gate.yml@refs/pull/1/merge"
      def self_path
        ref = @env['GITHUB_WORKFLOW_REF'].to_s
        ref[%r{(\.github/workflows/[^@]+)}, 1] || SELF_PATH
      end

      def gate_created_at(sha)
        own = @api.runs(sha).find { |r| r['id'].to_s == @env['GITHUB_RUN_ID'].to_s }
        own && Time.parse(own['created_at'])
      rescue GithubApi::Error
        nil
      end

      def wait(gate, sha)
        started = @clock.now
        rows = []
        loop do
          elapsed = @clock.now - started
          begin
            rows = gate.evaluate(runs: @api.runs(sha), check_runs: @api.check_runs(sha), elapsed: elapsed,
                                 now: @clock.now, jobs_for: method(:jobs_for))
            state = Gate.verdict(rows)
          rescue GithubApi::Error => e
            # Not a verdict: keep waiting, and let the deadline fail the gate.
            @out.puts "API error, will retry: #{e.message}"
            state = PENDING
          end
          return [rows, state] unless state == PENDING
          return [rows, :timed_out] if elapsed >= @timeout

          pending = rows.select { |r| r.state == PENDING }.map(&:name)
          @out.puts "[#{elapsed.round}s] waiting for: #{pending.join(', ')}"
          @sleeper.sleep(@poll)
        end
      end

      def jobs_for(run)
        @jobs_cache[[run['id'], run['run_attempt']]] ||= @api.jobs(run['id'], run['run_attempt'])
      end

      def report(rows, state, target)
        headline = case state
                   when PASSED then 'CI gate: PASSED. Every workflow that applies to this change succeeded.'
                   when :timed_out
                     "CI gate: FAILED. Still waiting after #{@timeout}s; unfinished checks are not a pass."
                   else 'CI gate: FAILED.'
                   end
        table = ['| Result | Workflow | Detail |', '| --- | --- | --- |']
        rows.sort_by { |r| [ORDER.index(r.state), r.name] }.each do |r|
          name = r.url ? "[#{r.name}](#{r.url})" : r.name
          detail = state != PASSED && r.state == PENDING ? "not finished when the gate stopped: #{r.detail}" : r.detail
          table << "| #{ICON[r.state]} | #{name} | #{detail} |"
        end
        failed_jobs = failed_job_lines(rows)
        text = [headline, '', "Commit `#{target[:sha]}`, event `#{target[:event]}`.", '', *table]
        text += ['', 'Failed jobs:', *failed_jobs] unless failed_jobs.empty?
        unless state == PASSED
          text += ['',
                   'After re-running a failed workflow, re-run this gate too: it does not re-evaluate by itself.']
        end

        @out.puts '', text
        summary = @env['GITHUB_STEP_SUMMARY']
        File.open(summary, 'a') { |f| f.puts(text) } if summary
      end

      def failed_job_lines(rows)
        rows.select { |r| r.state == FAILED && r.url }.flat_map do |row|
          run_id = row.url[%r{/runs/(\d+)}, 1]
          next [] unless run_id

          run = @api.run(run_id)
          jobs_for(run).reject { |j| %w[success skipped].include?(j['conclusion']) }
                       .map { |j| "- #{row.name}: #{j['name']} (#{j['conclusion'] || j['status']}) #{j['html_url']}" }
        rescue GithubApi::Error
          []
        end
      end
    end
  end
end

exit(Ci::Gate::Runner.new.call ? 0 : 1) if $PROGRAM_NAME == __FILE__
