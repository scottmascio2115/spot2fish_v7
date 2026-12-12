# frozen_string_literal: true

require 'spec_helper'
require_relative '../../script/ci/workflow_policy'

RSpec.describe Ci::WorkflowPolicy do
  let(:gate) do
    <<~YAML
      name: CI gate
      on:
        pull_request:
          types: [opened, synchronize, reopened, ready_for_review]
      permissions:
        contents: read
      concurrency:
        group: gate
      jobs:
        gate:
          name: CI gate
          runs-on: ubuntu-24.04
          timeout-minutes: 5
          steps:
            - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
    YAML
  end
  let(:good) do
    <<~YAML
      name: Good
      on:
        pull_request:
          types: [opened, synchronize, reopened, ready_for_review]
        push:
          branches: [main]
      permissions:
        contents: read
      concurrency:
        group: good
      jobs:
        test:
          runs-on: ubuntu-24.04
          timeout-minutes: 10
          services:
            postgres:
              image: postgres:16.6
          steps:
            - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
            - run: echo hello
    YAML
  end

  def rules(source, path: '.github/workflows/x.yml')
    workflows = [Ci::Workflow.new(path: '.github/workflows/ci-gate.yml', source: gate),
                 Ci::Workflow.new(path: path, source: source)]
    described_class.new(workflows).findings.map(&:rule)
  end

  it 'accepts a workflow that follows every rule' do
    expect(rules(good)).to be_empty
  end

  it 'holds for every workflow in this repository' do
    findings = described_class.new(Ci::Workflow.all(File.expand_path('../..', __dir__))).findings
    expect(findings.map(&:to_s)).to be_empty
  end

  {
    'a missing permissions block' => [->(s) { s.sub("permissions:\n  contents: read\n", '') }, 'permissions'],
    'permissions: write-all' => [lambda { |s|
      s.sub("permissions:\n  contents: read", 'permissions: write-all')
    }, 'permissions'],
    'a top-level write permission' => [->(s) { s.sub('contents: read', 'contents: write') }, 'permissions'],
    'pull_request_target' => [->(s) { s.sub("  push:\n", "  pull_request_target:\n  push:\n") }, 'triggers'],
    'workflow_run outside the requeue workflow' => [lambda { |s|
      s.sub("  push:\n", "  workflow_run:\n    workflows: [CI]\n  push:\n")
    }, 'triggers'],
    'a missing concurrency group' => [->(s) { s.sub("concurrency:\n  group: good\n", '') }, 'concurrency'],
    'pull_request types the gate does not start on' => [lambda { |s|
      s.sub('ready_for_review]', 'ready_for_review, labeled]')
    }, 'pull-request-types'],
    'default pull_request types (no ready_for_review)' => [lambda { |s|
      s.sub("    types: [opened, synchronize, reopened, ready_for_review]\n", '')
    }, 'pull-request-types'],
    'a secret in a pull_request workflow' => [->(s) { s.sub('echo hello', 'echo ${{ secrets.TOKEN }}') }, 'secrets'],
    'a job without timeout-minutes' => [->(s) { s.sub("    timeout-minutes: 10\n", '') }, 'timeout'],
    'a -latest runner' => [->(s) { s.sub('ubuntu-24.04', 'ubuntu-latest') }, 'runner'],
    'a service image with only a major version' => [->(s) { s.sub('postgres:16.6', 'postgres:16') }, 'image'],
    'a service image on latest' => [->(s) { s.sub('postgres:16.6', 'postgres:latest') }, 'image'],
    'an action pinned to a tag' => [->(s) { s.sub(/checkout@\h{40} # v7.0.1/, 'checkout@v7') }, 'pinned-actions'],
    'a SHA pin without its version comment' => [->(s) { s.sub(' # v7.0.1', '') }, 'pinned-actions'],
    'a second job named CI gate' => [->(s) { s.sub("  test:\n", "  test:\n    name: CI gate\n") }, 'one-gate']
  }.each do |description, (mutate, rule)|
    it "rejects #{description}" do
      mutated = mutate.call(good)
      expect(mutated).not_to eq(good)
      expect(rules(mutated)).to eq([rule])
    end
  end

  it 'allows workflow_run in the requeue workflow only' do
    source = good.sub("  push:\n", "  workflow_run:\n    workflows: [CI]\n  push:\n")
    expect(rules(source, path: '.github/workflows/requeue-unacquired.yml')).to be_empty
  end

  it 'requires the CI gate job to exist' do
    findings = described_class.new([Ci::Workflow.new(path: '.github/workflows/x.yml', source: good)]).findings
    expect(findings.map(&:rule)).to eq(['one-gate'])
  end
end
