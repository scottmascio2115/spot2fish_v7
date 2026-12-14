# frozen_string_literal: true

require_relative 'github_api'

module Ci
  # Was this push to main already tested, as this exact tree, by the same
  # workflow on its pull request? If so the heavy jobs of that workflow can be
  # skipped on main: running them again proves nothing new and only holds up
  # Heroku's "wait for CI" before the deploy.
  #
  # Every heavy workflow (ci.yml, heroku-build.yml, ...) starts with a small
  # `tested-on-pr` job that runs this on push events; its other jobs run when
  # the output `run` is not `false`. docs/ci.md, "No second run on main".
  #
  # It answers `skip` only when ALL of these hold, and `run` otherwise:
  #   * the pushed commit is the merge (squash or merge commit) of a merged
  #     pull request into the pushed branch, as GitHub records it;
  #   * the pushed commit's tree is byte-for-byte the pull request head's tree;
  #   * the head contains the pushed commit's first parent, so the merge ref the
  #     pull request run checked out had that same tree too;
  #   * the push changes no dependency or toolchain file (a fresh run on main
  #     is what saves the caches every pull request then restores);
  #   * this workflow's newest pull_request run for that head concluded
  #     `success`.
  # Any API error or missing data is `run`: the safe answer is a full run.
  class TestedOnPr
    # A push that changes one of these always runs in full, so main's caches
    # (bundler, yarn, buildpacks, browsers) are rebuilt for the new versions.
    ALWAYS_RUN = [
      'Gemfile', 'Gemfile.lock', 'package.json', 'yarn.lock',
      '.ruby-version', '.node-version', '.tool-versions'
    ].freeze

    Decision = Struct.new(:run, :reason, keyword_init: true) do
      def run? = run
    end

    def initialize(api:, event:, sha:, branch:, workflow_path:)
      @api = api
      @event = event
      @sha = sha
      @branch = branch
      @workflow_path = workflow_path
    end

    def decide
      return run("not a push (#{@event}): every job runs") unless @event == 'push'
      return run('no workflow file to look up') if @workflow_path.to_s.empty?

      check_pushed_commit
    rescue GithubApi::Error, KeyError, NoMethodError, TypeError => e
      run("could not check (#{e.class}): running every job")
    end

    # Writes `run=true|false` to $GITHUB_OUTPUT and the reason to the job
    # summary. Never fails the job: an error is a full run, not a red check.
    def self.main(env: ENV, api: nil, out: $stdout)
      workflow_path = env['GITHUB_WORKFLOW_REF'].to_s[%r{\A[^/]+/[^/]+/(.+?)@}, 1]
      decision = new(api: api || GithubApi.new(repo: env.fetch('GITHUB_REPOSITORY')),
                     event: env.fetch('GITHUB_EVENT_NAME'), sha: env.fetch('GITHUB_SHA'),
                     branch: env.fetch('GITHUB_REF_NAME'), workflow_path: workflow_path).decide
      line = decision.run? ? "Running every job: #{decision.reason}" : "Skipping the heavy jobs: #{decision.reason}"
      out.puts line
      File.write(env['GITHUB_OUTPUT'], "run=#{decision.run?}\n", mode: 'a') if env['GITHUB_OUTPUT']
      File.write(env['GITHUB_STEP_SUMMARY'], "#{line}\n", mode: 'a') if env['GITHUB_STEP_SUMMARY']
      decision
    end

    private

    def check_pushed_commit
      commit = @api.commit(@sha)
      parent = commit.fetch('parents').first&.fetch('sha')
      return run('the pushed commit has no parent') unless parent

      pull = merged_pull
      return run("no merged pull request into #{@branch} has #{short(@sha)} as its merge commit") unless pull

      head = pull.fetch('head').fetch('sha')
      verdict_for(commit, parent, pull.fetch('number'), head)
    end

    def verdict_for(commit, parent, number, head)
      tree = commit.fetch('commit').fetch('tree').fetch('sha')
      unless @api.commit(head).fetch('commit').fetch('tree').fetch('sha') == tree
        return run("PR ##{number}: its head #{short(head)} has a different tree from #{short(@sha)}")
      end
      return run("PR ##{number}: its head did not contain #{short(parent)} (merged while behind)") if
        @api.compare(parent, head).fetch('behind_by').positive?

      deps = @api.compare_files(parent, @sha) & ALWAYS_RUN
      return run("changes #{deps.join(', ')}: a full run refreshes main's caches") if deps.any?

      pr_run_verdict(number, head)
    end

    def pr_run_verdict(number, head)
      pr_run = @api.workflow_runs(File.basename(@workflow_path), head_sha: head, event: 'pull_request')
                   .max_by { |r| r['id'] }
      return run("PR ##{number}: no pull_request run of #{@workflow_path} for #{short(head)}") unless pr_run
      unless pr_run['status'] == 'completed' && pr_run['conclusion'] == 'success'
        return run("PR ##{number}: its run of #{@workflow_path} is #{pr_run['conclusion'] || pr_run['status']}")
      end

      Decision.new(run: false, reason: "PR ##{number} passed this workflow on the same tree " \
                                       "(head #{short(head)}, run #{pr_run['html_url']})")
    end

    def merged_pull
      @api.commit_pulls(@sha).find do |p|
        p['merged_at'] && p['merge_commit_sha'] == @sha && p.dig('base', 'ref') == @branch
      end
    end

    def run(reason) = Decision.new(run: true, reason: reason)

    def short(sha) = sha.to_s[0, 7]
  end
end

Ci::TestedOnPr.main if $PROGRAM_NAME == __FILE__
