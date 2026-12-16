# frozen_string_literal: true

require 'spec_helper'
require 'json'
require 'tmpdir'
require_relative '../../script/test_reliability/flake_detect'

# The comparison behind bin/flake-detect: which tests count as flaky, which as
# broken, and when the command fails.
RSpec.describe TestReliability::FlakeDetect do
  def run(label, outcomes, error: nil)
    described_class::Run.new(label:, command: "rspec --seed #{label}", error:,
                             outcomes: outcomes.to_h { |id, status| [id, { title: id, status:, message: 'boom' }] })
  end

  def report(runs)
    out = StringIO.new
    status = described_class.report(runs, out:)
    [status, out.string]
  end

  around do |example|
    saved = ENV.delete('GITHUB_STEP_SUMMARY')
    example.run
  ensure
    ENV['GITHUB_STEP_SUMMARY'] = saved if saved
  end

  it 'passes when every test gave the same passing result in every run' do
    status, text = report([run('1', { 'a' => :passed }), run('2', { 'a' => :passed })])

    expect(status).to eq(0)
    expect(text).to include('Every test gave the same result in every run.')
  end

  it 'reports a test that failed in one run and passed in another as flaky, with the failing seed' do
    status, text = report([run('seed 11', { 'a' => :passed, 'b' => :passed }),
                           run('seed 22', { 'a' => :failed, 'b' => :passed })])

    expect(status).to eq(1)
    expect(text).to include('Flaky: failed in some runs, passed in others')
    expect(text).to include('**a**: failed in 1 of 2 runs')
    expect(text).to include('seed 22: `rspec --seed seed 22`')
    expect(text).not_to include('**b**')
    expect(text).not_to include('Broken:')
  end

  it 'reports a test that failed in every run as broken, and fails' do
    status, text = report([run('1', { 'a' => :failed }), run('2', { 'a' => :failed })])

    expect(status).to eq(1)
    expect(text).to include('Broken: failed in every run')
    expect(text).not_to include('Flaky:')
  end

  it 'fails when a run broke outside any test, even with every test passing' do
    status, text = report([run('1', { 'a' => :passed }, error: '1 error(s) outside of examples'),
                           run('2', { 'a' => :passed })])

    expect(status).to eq(1)
    expect(text).to include('Run broke outside any test')
  end

  it 'writes the same report to the job summary' do
    Dir.mktmpdir do |dir|
      ENV['GITHUB_STEP_SUMMARY'] = File.join(dir, 'summary.md')
      report([run('seed 11', { 'a' => :passed }), run('seed 22', { 'a' => :failed })])

      expect(File.read(File.join(dir, 'summary.md'))).to include('**a**: failed in 1 of 2 runs')
    ensure
      ENV.delete('GITHUB_STEP_SUMMARY')
    end
  end

  describe 'reading RSpec results' do
    def result(examples, outside: 0, exit_status: 1)
      Dir.mktmpdir do |dir|
        path = File.join(dir, 'run.json')
        File.write(path, JSON.generate('examples' => examples,
                                       'summary' => { 'errors_outside_of_examples_count' => outside }))
        described_class.rspec_result('run 1', 'rspec', path, exit_status)
      end
    end

    it 'keeps passed and failed examples and leaves pending ones out' do
      read = result([{ 'id' => './a_spec.rb[1:1]', 'full_description' => 'a', 'status' => 'passed' },
                     { 'id' => './a_spec.rb[1:2]', 'full_description' => 'b', 'status' => 'failed',
                       'exception' => { 'message' => "\nexpected 1\n got 2" } },
                     { 'id' => './a_spec.rb[1:3]', 'full_description' => 'c', 'status' => 'pending' }])

      expect(read.outcomes.transform_values { |outcome| outcome[:status] })
        .to eq('./a_spec.rb[1:1]' => :passed, './a_spec.rb[1:2]' => :failed)
      expect(read.outcomes['./a_spec.rb[1:2]'][:message]).to eq('expected 1')
      expect(read.error).to be_nil
    end

    it 'marks the run as broken on an error outside of examples, a silent non-zero exit, or no results at all' do
      passed = [{ 'id' => 'x', 'full_description' => 'x', 'status' => 'passed' }]

      expect(result(passed, outside: 1).error).to include('outside of examples')
      expect(result(passed, exit_status: 1).error).to include('no failed example')
      expect(result(passed, exit_status: 0).error).to be_nil
      expect(described_class.rspec_result('run 1', 'rspec', '/nonexistent.json', 1).error).to include('without writing')
    end
  end

  describe 'reading Playwright results' do
    def result(tests, exit_status: 1, errors: [])
      Dir.mktmpdir do |dir|
        path = File.join(dir, 'playwright.json')
        suites = [{ 'title' => 'smoke.spec.ts', 'suites' => [{ 'title' => 'as a guest', 'specs' => [
          { 'title' => 'landing page renders', 'tests' => tests }
        ] }] }]
        File.write(path, JSON.generate('suites' => suites, 'errors' => errors))
        described_class.playwright_result(path, 2, 'npx playwright test', exit_status)
      end
    end

    # Like Playwright's real report: no repeatEachIndex, the repetitions of a
    # test are listed in order (the index argument only documents which).
    def repetition(_index, status)
      { 'projectName' => 'chromium', 'results' => [{ 'status' => status, 'error' => { 'message' => 'Timed out' } }] }
    end

    it 'tells repetitions apart in a real --repeat-each 2 report, which has no repeatEachIndex' do
      path = file_fixture('playwright_repeat_each_2.json').to_s
      expect(File.read(path)).not_to include('repeatEachIndex')

      runs = described_class.playwright_result(path, 2, 'npx playwright test', 1)
      expect(runs.map { |run| run.outcomes.size }).to eq([4, 4])

      found = described_class.findings(runs)
      expect(found.map(&:kind).uniq).to eq([:flaky])
      expect(found.map(&:title)).to contain_exactly('chromium › smoke.spec.ts › as a guest › flaky once',
                                                    'mobile › smoke.spec.ts › as a guest › flaky once')
      expect(found.flat_map { |finding| finding.failed_runs.map(&:label) }.uniq).to eq(['repetition 2 of 2'])
    end

    it 'treats each repetition as a run of the test, so a mixed result is flaky' do
      runs = result([repetition(0, 'passed'), repetition(1, 'timedOut')])
      finding = described_class.findings(runs).sole

      expect(finding.kind).to eq(:flaky)
      expect(finding.title).to eq('chromium › smoke.spec.ts › as a guest › landing page renders')
      expect(finding.failed_runs.map(&:label)).to eq(['repetition 2 of 2'])
    end

    it 'leaves skipped tests out and marks a failure outside any test' do
      expect(described_class.findings(result([repetition(0, 'skipped'), repetition(1, 'skipped')], exit_status: 0)))
        .to be_empty
      expect(result([repetition(0, 'passed')], errors: [{ 'message' => 'global setup failed' }]).first.error)
        .to include('global setup failed')
      expect(result([repetition(0, 'passed'), repetition(1, 'passed')], exit_status: 1).first.error)
        .to include('no failed test')
    end
  end
end
