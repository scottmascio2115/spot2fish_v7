# frozen_string_literal: true

require 'json'
require 'open3'

module Ci
  # The few GitHub REST calls the CI scripts make, through the `gh` CLI that
  # every hosted runner ships (it reads GH_TOKEN). Reads are retried, because
  # a 502 or a rate-limit answer from the API is not a verdict on a commit.
  class GithubApi
    class Error < StandardError; end

    def initialize(repo:, attempts: 4, delay: 5)
      @repo = repo
      @attempts = attempts
      @delay = delay
    end

    # Workflow runs for one commit, newest first.
    def runs(sha) = pages("actions/runs?head_sha=#{sha}&per_page=100").flat_map { |page| page['workflow_runs'] }

    def run(run_id) = get("actions/runs/#{run_id}")

    def jobs(run_id, attempt)
      pages("actions/runs/#{run_id}/attempts/#{attempt}/jobs?per_page=100").flat_map { |page| page['jobs'] }
    end

    def check_runs(sha)
      pages("commits/#{sha}/check-runs?per_page=100").flat_map { |page| page['check_runs'] }
    end

    def annotations(check_run_id) = pages("check-runs/#{check_run_id}/annotations?per_page=100").flatten

    def pull(number) = get("pulls/#{number}")

    def pull_files(number)
      pages("pulls/#{number}/files?per_page=100").flatten.flat_map do |f|
        [f['filename'], f['previous_filename']]
      end.compact
    end

    # Files changed between two commits (what a push's path filters see).
    def compare_files(base, head)
      pages("compare/#{base}...#{head}?per_page=100")
        .flat_map { |page| page['files'] || [] }
        .flat_map { |f| [f['filename'], f['previous_filename']] }.compact.uniq
    end

    def commit(sha) = get("commits/#{sha}")

    # Pull requests GitHub associates with a commit (for a merge commit: the
    # pull request it merged).
    def commit_pulls(sha) = pages("commits/#{sha}/pulls?per_page=100").flatten

    # ahead_by / behind_by / status of head relative to base.
    def compare(base, head) = get("compare/#{base}...#{head}?per_page=1")

    def workflow_runs(file, head_sha:, event:)
      pages("actions/workflows/#{file}/runs?head_sha=#{head_sha}&event=#{event}&per_page=100")
        .flat_map { |page| page['workflow_runs'] }
    end

    def rerun_failed_jobs(run_id) = gh('api', '-X', 'POST', "repos/#{@repo}/actions/runs/#{run_id}/rerun-failed-jobs")

    private

    def get(path) = JSON.parse(with_retries { gh('api', "repos/#{@repo}/#{path}") })

    def pages(path)
      JSON.parse(with_retries { gh('api', '--paginate', '--slurp', "repos/#{@repo}/#{path}") })
    end

    def with_retries
      tries = 0
      begin
        tries += 1
        yield
      rescue Error
        raise if tries >= @attempts

        sleep(@delay * tries)
        retry
      end
    end

    def gh(*args)
      out, err, status = Open3.capture3('gh', *args)
      raise Error, "gh #{args.join(' ')} failed: #{err.strip}" unless status.success?

      out
    end
  end
end
