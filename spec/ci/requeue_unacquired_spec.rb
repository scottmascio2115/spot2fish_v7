# frozen_string_literal: true

require 'spec_helper'
require 'stringio'
require_relative '../../script/ci/requeue_unacquired'

RSpec.describe Ci::RequeueUnacquired do
  # What GitHub reported for a real macOS job that never got a runner.
  let(:unacquired_job) do
    { 'id' => 7, 'conclusion' => 'cancelled', 'steps' => [], 'runner_id' => 0, 'runner_name' => '' }
  end
  let(:not_acquired) do
    [{ 'message' => 'The job was not acquired by Runner of type hosted even after multiple attempts' }]
  end
  let(:out) { StringIO.new }

  def api(run:, jobs:, annotations: [])
    instance_double(Ci::GithubApi, run: run, jobs: jobs, annotations: annotations, rerun_failed_jobs: '')
  end

  def requeue(api, dry_run: false) = described_class.new(run_id: '42', api: api, dry_run: dry_run, out: out).call

  def run(conclusion: 'failure', attempt: 1) = { 'conclusion' => conclusion, 'run_attempt' => attempt }

  it 're-runs the failed jobs of a first attempt that no runner picked up' do
    client = api(run: run, jobs: [unacquired_job], annotations: not_acquired)
    expect(requeue(client)).to eq(:requeued)
    expect(client).to have_received(:rerun_failed_jobs).with('42').once
  end

  it 'never re-runs a second attempt, so it cannot loop' do
    client = api(run: run(attempt: 2), jobs: [unacquired_job], annotations: not_acquired)
    expect(requeue(client)).to eq(:left_alone)
    expect(client).not_to have_received(:rerun_failed_jobs)
  end

  it 'leaves a run alone when a failed job executed steps (a real failure)' do
    real = unacquired_job.merge('conclusion' => 'failure', 'steps' => [{ 'name' => 'Run tests' }], 'runner_id' => 9,
                                'runner_name' => 'GitHub Actions 9')
    client = api(run: run, jobs: [real], annotations: not_acquired)
    expect(requeue(client)).to eq(:left_alone)
    expect(client).not_to have_received(:rerun_failed_jobs)
  end

  it 'leaves a run alone when one job never started but another really failed' do
    real = { 'id' => 8, 'conclusion' => 'failure', 'steps' => [{ 'name' => 'x' }], 'runner_id' => 9,
             'runner_name' => 'r' }
    client = api(run: run, jobs: [unacquired_job, real], annotations: not_acquired)
    expect(requeue(client)).to eq(:left_alone)
  end

  it 'leaves a cancelled run alone (superseded by a push, or cancelled by hand)' do
    client = api(run: run(conclusion: 'cancelled'), jobs: [unacquired_job], annotations: not_acquired)
    expect(requeue(client)).to eq(:left_alone)
    expect(client).not_to have_received(:rerun_failed_jobs)
  end

  it 'leaves a run alone without GitHub\'s own "not acquired" annotation' do
    client = api(run: run, jobs: [unacquired_job],
                 annotations: [{ 'message' => 'Process completed with exit code 1.' }])
    expect(requeue(client)).to eq(:left_alone)
  end

  it 'leaves a successful run alone' do
    client = api(run: run(conclusion: 'success'), jobs: [{ 'conclusion' => 'success' }])
    expect(requeue(client)).to eq(:left_alone)
  end

  it 'only reports what it would do in a dry run' do
    client = api(run: run, jobs: [unacquired_job], annotations: not_acquired)
    expect(requeue(client, dry_run: true)).to eq(:would_requeue)
    expect(client).not_to have_received(:rerun_failed_jobs)
  end
end
