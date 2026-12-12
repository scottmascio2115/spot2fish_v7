# frozen_string_literal: true

require_relative 'github_api'
require_relative 'unacquired'

module Ci
  # Re-runs the failed jobs of ONE workflow run, ONCE, when the run failed only
  # because no runner ever picked its jobs up (see Ci::Unacquired). Called by
  # .github/workflows/requeue-unacquired.yml when an iOS workflow completes.
  #
  # It cannot loop: it acts only on a run's first attempt, and a re-run is
  # attempt 2. It cannot hide a real failure: a job that executed even one
  # step is never re-run.
  #
  #   RUN_ID=123 GITHUB_REPOSITORY=owner/repo ruby script/ci/requeue_unacquired.rb
  #   DRY_RUN=1 ...   prints the decision without re-running anything
  class RequeueUnacquired
    def initialize(run_id:, api:, dry_run: false, out: $stdout)
      @run_id = run_id
      @api = api
      @dry_run = dry_run
      @out = out
    end

    # Returns :requeued, :would_requeue or :left_alone.
    def call
      run = @api.run(@run_id)
      reason = refusal(run)
      if reason
        @out.puts "Run #{@run_id} left alone: #{reason}."
        return :left_alone
      end

      if @dry_run
        @out.puts "Run #{@run_id}: no runner picked its jobs up. DRY_RUN is set, so nothing is re-run."
        return :would_requeue
      end

      @api.rerun_failed_jobs(@run_id)
      @out.puts "Run #{@run_id}: no runner picked its jobs up. Re-ran its failed jobs (the only automatic retry)."
      :requeued
    end

    private

    def refusal(run)
      unless run['run_attempt'] == 1
        return "it is on attempt #{run['run_attempt']}, and only a first attempt is ever re-run"
      end
      return "it concluded #{run['conclusion'].inspect}, not failure" unless run['conclusion'] == 'failure'

      jobs = @api.jobs(@run_id, 1)
      annotations = ->(job) { @api.annotations(job['id']) }
      return nil if Unacquired.match?(run, jobs, annotations_for: annotations)

      'a job executed steps, or GitHub did not report "not acquired by Runner": that is a real result'
    end
  end
end

if $PROGRAM_NAME == __FILE__
  run_id = ENV.fetch('RUN_ID')
  abort "RUN_ID must be a number, got #{run_id.inspect}" unless run_id.match?(/\A\d+\z/)

  api = Ci::GithubApi.new(repo: ENV.fetch('GITHUB_REPOSITORY'))
  Ci::RequeueUnacquired.new(run_id: run_id, api: api, dry_run: ENV['DRY_RUN'].to_s != '').call
end
