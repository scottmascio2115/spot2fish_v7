# frozen_string_literal: true

require 'spec_helper'
require 'stringio'
require 'tmpdir'
require_relative '../../script/ci/tested_on_pr'

RSpec.describe Ci::TestedOnPr do
  let(:sha) { 'a' * 40 }
  let(:parent) { 'b' * 40 }
  let(:head) { 'c' * 40 }
  let(:api) { instance_double(Ci::GithubApi) }
  let(:pull) do
    { 'number' => 42, 'merged_at' => '2026-12-14T10:00:00Z', 'merge_commit_sha' => sha,
      'base' => { 'ref' => 'main' }, 'head' => { 'sha' => head } }
  end
  let(:pr_run) do
    { 'id' => 9, 'status' => 'completed', 'conclusion' => 'success', 'html_url' => 'https://example.test/run/9' }
  end

  def commit(tree, parents: [parent])
    { 'commit' => { 'tree' => { 'sha' => tree } }, 'parents' => parents.map { |sha| { 'sha' => sha } } }
  end

  before do
    allow(api).to receive(:commit).with(sha).and_return(commit('tree1'))
    allow(api).to receive(:commit).with(head).and_return(commit('tree1'))
    allow(api).to receive_messages(commit_pulls: [pull], compare: { 'behind_by' => 0 },
                                   compare_files: ['app/models/spot.rb'], workflow_runs: [pr_run])
  end

  def decide(event: 'push', workflow_path: '.github/workflows/ci.yml')
    described_class.new(api: api, event: event, sha: sha, branch: 'main', workflow_path: workflow_path).decide
  end

  it 'skips when the merged pull request passed this workflow on the same tree' do
    decision = decide
    expect(decision.run?).to be(false)
    expect(decision.reason).to include('PR #42', 'run https://example.test/run/9')
    expect(api).to have_received(:workflow_runs).with('ci.yml', head_sha: head, event: 'pull_request')
  end

  it 'runs every job on pull requests without asking the API' do
    expect(decide(event: 'pull_request').run?).to be(true)
    expect(api).not_to have_received(:commit)
  end

  it 'runs when no merged pull request has this commit as its merge commit' do
    allow(api).to receive(:commit_pulls).and_return([pull.merge('merge_commit_sha' => 'd' * 40)])
    expect(decide.run?).to be(true)
    allow(api).to receive(:commit_pulls).and_return([pull.merge('merged_at' => nil)])
    expect(decide.run?).to be(true)
    allow(api).to receive(:commit_pulls).and_return([pull.merge('base' => { 'ref' => 'release' })])
    expect(decide.run?).to be(true)
    allow(api).to receive(:commit_pulls).and_return([])
    expect(decide.run?).to be(true)
  end

  it 'runs when the tree differs from the tested head' do
    allow(api).to receive(:commit).with(head).and_return(commit('tree2'))
    expect(decide).to have_attributes(run: true, reason: include('different tree'))
  end

  it 'runs when the head was behind the branch it merged into' do
    allow(api).to receive(:compare).with(parent, head).and_return({ 'behind_by' => 1 })
    expect(decide).to have_attributes(run: true, reason: include('merged while behind'))
  end

  it 'runs when the push changes a dependency or toolchain file' do
    %w[Gemfile.lock yarn.lock package.json .ruby-version].each do |file|
      allow(api).to receive(:compare_files).with(parent, sha).and_return(['app/x.rb', file])
      expect(decide).to have_attributes(run: true, reason: include(file))
    end
  end

  it 'runs unless the newest pull request run of this workflow succeeded' do
    allow(api).to receive(:workflow_runs).and_return([pr_run, pr_run.merge('id' => 10, 'conclusion' => 'failure')])
    expect(decide).to have_attributes(run: true, reason: include('failure'))
    allow(api).to receive(:workflow_runs).and_return([pr_run.merge('status' => 'in_progress', 'conclusion' => nil)])
    expect(decide.run?).to be(true)
    allow(api).to receive(:workflow_runs).and_return([])
    expect(decide.run?).to be(true)
  end

  it 'runs when the commit has no parent or there is no workflow path' do
    allow(api).to receive(:commit).with(sha).and_return(commit('tree1', parents: []))
    expect(decide.run?).to be(true)
    expect(decide(workflow_path: '').run?).to be(true)
  end

  it 'runs, never fails, when the API errors or answers with something unexpected' do
    allow(api).to receive(:commit_pulls).and_raise(Ci::GithubApi::Error, 'HTTP 502')
    expect(decide).to have_attributes(run: true, reason: include('Ci::GithubApi::Error'))
    allow(api).to receive(:commit_pulls).and_return([pull.merge('head' => nil)])
    expect(decide.run?).to be(true)
  end

  describe '.main' do
    it 'writes run=false to GITHUB_OUTPUT and the reason to the job summary' do
      Dir.mktmpdir do |dir|
        env = { 'GITHUB_WORKFLOW_REF' => 'owner/repo/.github/workflows/ci.yml@refs/heads/main',
                'GITHUB_REPOSITORY' => 'owner/repo', 'GITHUB_EVENT_NAME' => 'push', 'GITHUB_SHA' => sha,
                'GITHUB_REF_NAME' => 'main', 'GITHUB_OUTPUT' => "#{dir}/out", 'GITHUB_STEP_SUMMARY' => "#{dir}/sum" }
        described_class.main(env: env, api: api, out: StringIO.new)
        expect(File.read("#{dir}/out")).to eq("run=false\n")
        expect(File.read("#{dir}/sum")).to include('Skipping the heavy jobs')
      end
    end
  end
end
