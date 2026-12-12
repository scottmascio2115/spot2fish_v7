# frozen_string_literal: true

require 'spec_helper'
require 'stringio'
require_relative '../../script/ci/gate'

RSpec.describe Ci::Gate do
  def workflow(file, name, on)
    Ci::Workflow.new(path: ".github/workflows/#{file}", source: "name: #{name}\non:\n#{on}")
  end

  let(:workflows) do
    [
      workflow('ci-gate.yml', 'CI gate', "  pull_request:\n  push:\n    branches: [main]\n"),
      workflow('ci.yml', 'CI', "  pull_request:\n    paths-ignore: [\"**/*.md\"]\n  push:\n    branches: [main]\n"),
      workflow('secrets.yml', 'Secret scan', "  pull_request:\n  push:\n    branches: [main]\n"),
      workflow('ios.yml', 'iOS', "  pull_request:\n    paths: [\"ios/**\"]\n"),
      workflow('smoke.yml', 'Production smoke tests', "  schedule:\n    - cron: '1 1 * * *'\n")
    ]
  end
  let(:now) { Time.utc(2026, 12, 11, 12, 0, 0) }
  let(:files) { ['app/models/spot.rb'] }

  def gate(changed_files: files, event: 'pull_request', **)
    described_class.new(workflows: workflows, event: event, branch: 'main', changed_files: changed_files,
                        self_path: '.github/workflows/ci-gate.yml', **)
  end

  def run(file, **extra)
    conclusion, status, id, event, attempt =
      { conclusion: 'success', status: 'completed', id: 1, event: 'pull_request', attempt: 1 }
      .merge(extra.slice(:conclusion, :status, :id, :event, :attempt)).values
    extra = extra.except(:conclusion, :status, :id, :event, :attempt)
    { 'id' => id, 'name' => file, 'path' => ".github/workflows/#{file}", 'event' => event, 'status' => status,
      'conclusion' => status == 'completed' ? conclusion : nil, 'run_attempt' => attempt,
      'html_url' => "https://example.test/runs/#{id}", 'created_at' => now.iso8601,
      'updated_at' => now.iso8601 }.merge(extra)
  end

  # Past the settle and appear-grace periods unless a spec says otherwise.
  def verdict(gate, runs, check_runs: [], elapsed: 700, jobs_for: ->(_) { [] })
    rows = gate.evaluate(runs: runs, check_runs: check_runs, elapsed: elapsed, now: now, jobs_for: jobs_for)
    [described_class.verdict(rows), rows]
  end

  def row(rows, name) = rows.find { |r| r.name == name }

  it 'expects the workflows whose triggers and path filters select the change, never itself' do
    expect(gate.expected.map(&:name)).to eq(['CI', 'Secret scan'])
    expect(gate(changed_files: ['docs/ci.md']).expected.map(&:name)).to eq(['Secret scan'])
    expect(gate(changed_files: ['ios/App.swift']).expected.map(&:name)).to eq(['CI', 'Secret scan', 'iOS'])
    expect(gate(changed_files: nil).expected.map(&:name)).to eq(['CI', 'Secret scan', 'iOS'])
  end

  it 'passes when every expected workflow succeeded' do
    state, rows = verdict(gate, [run('ci.yml'), run('secrets.yml')])
    expect(state).to eq(:passed)
    expect(row(rows, 'iOS').state).to eq(:not_applicable)
    expect(row(rows, 'Production smoke tests').state).to eq(:not_applicable)
  end

  %w[failure cancelled timed_out action_required startup_failure stale neutral skipped].each do |conclusion|
    it "fails when a workflow concluded #{conclusion}" do
      state, rows = verdict(gate, [run('ci.yml', conclusion: conclusion), run('secrets.yml')])
      expect(state).to eq(:failed)
      expect(row(rows, 'CI').state).to eq(:failed)
    end
  end

  it 'fails at once on a failure, without waiting for the workflows still running' do
    state, = verdict(gate, [run('ci.yml', conclusion: 'failure'), run('secrets.yml', status: 'in_progress')],
                     elapsed: 5)
    expect(state).to eq(:failed)
  end

  it 'waits while a workflow is queued or running' do
    %w[queued in_progress waiting requested pending].each do |status|
      state, = verdict(gate, [run('ci.yml', status: status), run('secrets.yml')])
      expect(state).to eq(:pending)
    end
  end

  it 'waits for an expected workflow that has not started, then fails it as missing' do
    state, = verdict(gate, [run('secrets.yml')], elapsed: 599)
    expect(state).to eq(:pending)

    state, rows = verdict(gate, [run('secrets.yml')], elapsed: 600)
    expect(state).to eq(:failed)
    expect(row(rows, 'CI').detail).to start_with('MISSING')
  end

  it 'does not pass when nothing ran at all' do
    state, = verdict(gate(changed_files: []), [])
    expect(state).to eq(:failed)
  end

  it 'does not conclude before the settle period, so a late run is still seen' do
    runs = [run('ci.yml'), run('secrets.yml')]
    expect(verdict(gate, runs, elapsed: 89).first).to eq(:pending)
    expect(verdict(gate, runs, elapsed: 90).first).to eq(:passed)
  end

  it 'judges a workflow that ran although its path filter was not expected to match' do
    state, rows = verdict(gate, [run('ci.yml'), run('secrets.yml'), run('ios.yml', conclusion: 'failure')])
    expect(state).to eq(:failed)
    expect(row(rows, 'iOS').state).to eq(:failed)
  end

  it 'judges a run of a workflow file the checkout does not have' do
    state, rows = verdict(gate, [run('ci.yml'), run('secrets.yml'), run('new.yml', conclusion: 'cancelled')])
    expect(state).to eq(:failed)
    expect(row(rows, 'new.yml').state).to eq(:failed)
  end

  it 'uses the newest run of a workflow, so a superseded cancelled run does not count' do
    runs = [run('ci.yml', conclusion: 'cancelled', id: 1), run('ci.yml', id: 2), run('secrets.yml')]
    expect(verdict(gate, runs).first).to eq(:passed)

    runs = [run('ci.yml', id: 1), run('ci.yml', conclusion: 'cancelled', id: 2), run('secrets.yml')]
    expect(verdict(gate, runs).first).to eq(:failed)
  end

  it 'ignores runs of other events and its own runs' do
    runs = [run('ci.yml'), run('secrets.yml'), run('ci.yml', conclusion: 'failure', id: 9, event: 'push'),
            run('ci-gate.yml', conclusion: 'failure', id: 10)]
    expect(verdict(gate, runs).first).to eq(:passed)
  end

  it 'on a push, expects the push workflows and reads push runs' do
    push_gate = gate(event: 'push')
    expect(push_gate.expected.map(&:name)).to eq(['CI', 'Secret scan'])
    expect(verdict(push_gate, [run('ci.yml'), run('secrets.yml')]).first).to eq(:failed) # pull_request runs: missing
    expect(verdict(push_gate, [run('ci.yml', event: 'push'), run('secrets.yml', event: 'push')]).first).to eq(:passed)
  end

  describe 'a run left over from an earlier event on the same commit (draft, then ready for review)' do
    let(:created) { now }
    let(:old) { (now - 300).iso8601 }

    it 'is waited out instead of judged, then judged as it stands' do
      gate = gate(gate_created_at: created)
      runs = [run('ci.yml', conclusion: 'skipped', 'created_at' => old), run('secrets.yml')]
      expect(verdict(gate, runs, elapsed: 120).first).to eq(:pending)
      expect(verdict(gate, runs, elapsed: 600).first).to eq(:failed)
    end

    it 'gives way to the new run once it exists' do
      gate = gate(gate_created_at: created)
      runs = [run('ci.yml', conclusion: 'skipped', 'created_at' => old, id: 1), run('ci.yml', id: 2),
              run('secrets.yml')]
      expect(verdict(gate, runs, elapsed: 120).first).to eq(:passed)
    end
  end

  describe 'a job no runner picked up' do
    let(:unacquired) { [{ 'conclusion' => 'cancelled', 'steps' => [], 'runner_id' => 0, 'runner_name' => '' }] }
    let(:runs) { [run('ci.yml', conclusion: 'failure'), run('secrets.yml')] }

    it 'is waited for while the automatic requeue can still happen' do
      expect(verdict(gate, runs, jobs_for: ->(_) { unacquired }).first).to eq(:pending)
    end

    it 'fails once the requeue grace has passed' do
      late = [run('ci.yml', conclusion: 'failure', 'updated_at' => (now - 421).iso8601), run('secrets.yml')]
      expect(verdict(gate, late, jobs_for: ->(_) { unacquired }).first).to eq(:failed)
    end

    it 'fails when the second attempt is not acquired either' do
      again = [run('ci.yml', conclusion: 'failure', attempt: 2), run('secrets.yml')]
      expect(verdict(gate, again, jobs_for: ->(_) { unacquired }).first).to eq(:failed)
    end

    it 'is not confused with a job that ran and failed' do
      ran = [{ 'conclusion' => 'failure', 'steps' => [{ 'name' => 'x' }], 'runner_id' => 3, 'runner_name' => 'r' }]
      expect(verdict(gate, runs, jobs_for: ->(_) { ran }).first).to eq(:failed)
    end
  end

  describe 'checks from outside GitHub Actions' do
    def check(conclusion, status: 'completed', slug: 'some-app', id: 1)
      { 'id' => id, 'name' => 'external', 'status' => status, 'conclusion' => conclusion, 'app' => { 'slug' => slug } }
    end
    let(:runs) { [run('ci.yml'), run('secrets.yml')] }

    it 'fail the gate when they failed, and hold it while they run' do
      expect(verdict(gate, runs, check_runs: [check('failure')]).first).to eq(:failed)
      expect(verdict(gate, runs, check_runs: [check(nil, status: 'in_progress')]).first).to eq(:pending)
      expect(verdict(gate, runs, check_runs: [check('success')]).first).to eq(:passed)
    end

    it 'are not double-counted when they are GitHub Actions jobs' do
      expect(verdict(gate, runs, check_runs: [check('failure', slug: 'github-actions')]).first).to eq(:passed)
    end
  end

  describe Ci::Gate::Runner do
    let(:clock) { class_double(Time, now: now) }
    let(:sleeper) { class_double(Kernel, sleep: nil) }
    let(:out) { StringIO.new }
    let(:env) do
      { 'GITHUB_REPOSITORY' => 'o/r', 'GITHUB_EVENT_NAME' => 'pull_request', 'GATE_PR_NUMBER' => '5',
        'GATE_HEAD_SHA' => 'abc', 'GATE_BASE_REF' => 'main', 'GITHUB_RUN_ID' => '99', 'GATE_POLL' => '60',
        'GITHUB_WORKFLOW_REF' => 'o/r/.github/workflows/ci-gate.yml@refs/pull/5/merge', 'GATE_TIMEOUT' => '600' }
    end
    let(:api) { instance_double(Ci::GithubApi, pull_files: files, check_runs: [], jobs: [], run: {}) }

    before do
      elapsed = 0
      allow(clock).to receive(:now) { now + elapsed }
      allow(sleeper).to receive(:sleep) { |seconds| elapsed += seconds }
      allow(Ci::Workflow).to receive(:all).and_return(workflows)
    end

    def call = described_class.new(env: env, api: api, out: out, clock: clock, sleeper: sleeper).call

    it 'polls until every workflow has finished, then passes' do
      allow(api).to receive(:runs).and_return(
        [run('ci.yml', status: 'queued'), run('secrets.yml')],
        [run('ci.yml', status: 'in_progress'), run('secrets.yml')],
        [run('ci.yml'), run('secrets.yml')]
      )
      expect(call).to be(true)
      expect(out.string).to include('CI gate: PASSED')
    end

    it 'fails when a workflow is still running at the deadline' do
      allow(api).to receive(:runs).and_return([run('ci.yml', status: 'in_progress'), run('secrets.yml')])
      expect(call).to be(false)
      expect(out.string).to include('Still waiting after 600s')
    end

    it 'fails, with the failed job named, when a workflow failed' do
      allow(api).to receive_messages(
        runs: [run('ci.yml', conclusion: 'failure', id: 7), run('secrets.yml')],
        run: run('ci.yml', conclusion: 'failure', id: 7),
        jobs: [{ 'name' => 'RSpec (system)', 'conclusion' => 'failure', 'html_url' => 'https://example.test/job/1',
                 'steps' => [{ 'name' => 'x' }], 'runner_id' => 1, 'runner_name' => 'r' }]
      )
      expect(call).to be(false)
      expect(out.string).to include('CI gate: FAILED', 'RSpec (system) (failure)')
    end

    it 'never passes on API errors: it keeps waiting and the deadline fails it' do
      allow(api).to receive(:runs).and_raise(Ci::GithubApi::Error, 'HTTP 502')
      expect(call).to be(false)
      expect(out.string).to include('API error, will retry')
    end

    it 'recovers from an API error once the API answers again' do
      answers = [-> { raise Ci::GithubApi::Error, 'HTTP 502' }, -> { [run('ci.yml'), run('secrets.yml')] }]
      allow(api).to receive(:runs) { (answers.size > 1 ? answers.shift : answers.first).call }
      expect(call).to be(true)
    end

    it 'expects every workflow when a push has no usable "before" commit' do
      env.merge!('GITHUB_EVENT_NAME' => 'push', 'GITHUB_SHA' => 'abc', 'GITHUB_REF_NAME' => 'main',
                 'GATE_BEFORE' => '0000000000000000000000000000000000000000')
      allow(api).to receive(:runs).and_return([run('ci.yml', event: 'push'), run('secrets.yml', event: 'push')])
      expect(call).to be(true)
      expect(out.string).to include('Changed files: unknown')
    end

    it 'evaluates a pull request by number when run by hand' do
      env.merge!('GITHUB_EVENT_NAME' => 'workflow_dispatch', 'GATE_PR' => '5')
      allow(api).to receive_messages(pull: { 'head' => { 'sha' => 'abc' }, 'base' => { 'ref' => 'main' } },
                                     runs: [run('ci.yml'), run('secrets.yml', conclusion: 'cancelled')])
      expect(call).to be(false)
      expect(api).to have_received(:runs).with('abc').at_least(:once)
    end
  end
end
