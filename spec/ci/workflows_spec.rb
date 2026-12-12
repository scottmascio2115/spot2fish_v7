# frozen_string_literal: true

require 'spec_helper'
require_relative '../../script/ci/workflows'

RSpec.describe Ci::Workflow do
  def workflow(yaml) = described_class.new(path: '.github/workflows/x.yml', source: yaml)

  describe Ci::Glob do
    {
      ['**/*.md', 'README.md'] => true,
      ['**/*.md', 'docs/a/b.md'] => true,
      ['**/*.md', 'docs/a/b.rb'] => false,
      ['docs/**', 'docs/a/b.md'] => true,
      ['docs/**', 'app/docs/a.md'] => false,
      ['ios/**', 'ios/Spot2fish/App.swift'] => true,
      ['bin/ci-*', 'bin/ci-retry'] => true,
      ['bin/ci-*', 'bin/ci-x/y'] => false,
      ['*.rb', 'a.rb'] => true,
      ['*.rb', 'app/a.rb'] => false,
      ['Gemfile', 'Gemfile.lock'] => false,
      ['.github/**', '.github/workflows/ci.yml'] => true,
      %w[main main] => true,
      ['releases/**', 'releases/1/2'] => true,
      ['releases/*', 'releases/1/2'] => false
    }.each do |(pattern, value), expected|
      it "#{pattern.inspect} #{expected ? 'matches' : 'does not match'} #{value.inspect}" do
        expect(described_class.match?(pattern, value)).to be(expected)
      end
    end

    it 'lets a later ! pattern take a file back out, and a later pattern put it back' do
      expect(described_class.selected?(['docs/**', '!docs/keep.md'], 'docs/keep.md')).to be(false)
      expect(described_class.selected?(['docs/**', '!docs/keep.md', 'docs/keep.*'], 'docs/keep.md')).to be(true)
    end
  end

  it 'reads the `on` key although YAML parses it as true, in all three shapes' do
    expect(workflow("on: push\n").triggers).to eq('push' => {})
    expect(workflow("on: [push, pull_request]\n").triggers.keys).to eq(%w[push pull_request])
    expect(workflow("on:\n  pull_request:\n  push:\n    branches: [main]\n").triggers)
      .to eq('pull_request' => {}, 'push' => { 'branches' => ['main'] })
  end

  describe '#applies?' do
    let(:ignoring) do
      workflow(<<~YAML)
        on:
          pull_request:
            paths-ignore: ["**/*.md", "docs/**"]
          push:
            branches: [main]
      YAML
    end
    let(:selecting) { workflow("on:\n  pull_request:\n    paths: [\"ios/**\", \"!ios/README.txt\"]\n") }

    def applies?(workflow, files, event: 'pull_request', branch: 'main')
      workflow.applies?(event: event, branch: branch, changed_files: files)
    end

    it 'paths-ignore: runs unless every changed file is ignored' do
      expect(applies?(ignoring, ['README.md', 'docs/ci.md'])).to be(false)
      expect(applies?(ignoring, ['README.md', 'app/models/spot.rb'])).to be(true)
    end

    it 'paths: runs when at least one changed file is selected' do
      expect(applies?(selecting, ['app/models/spot.rb'])).to be(false)
      expect(applies?(selecting, ['ios/README.txt'])).to be(false)
      expect(applies?(selecting, ['app/models/spot.rb', 'ios/App.swift'])).to be(true)
    end

    it 'treats an unknown file list as a match, so the workflow is expected' do
      expect(applies?(selecting, nil)).to be(true)
    end

    it 'applies the branch filter of the event' do
      expect(applies?(ignoring, ['a.rb'], event: 'push', branch: 'main')).to be(true)
      expect(applies?(ignoring, ['a.rb'], event: 'push', branch: 'feature')).to be(false)
    end

    it 'does not apply to an event the workflow has no trigger for' do
      expect(applies?(selecting, ['ios/App.swift'], event: 'push')).to be(false)
    end
  end

  it 'loads every workflow file in the repository' do
    paths = described_class.all(File.expand_path('../..', __dir__)).map(&:path)
    expect(paths).to include('.github/workflows/ci.yml', '.github/workflows/ci-gate.yml')
  end
end
