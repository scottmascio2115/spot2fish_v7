# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ScheduledRuns do
  describe '.describe_cron' do
    let(:winter) { Time.utc(2026, 12, 12, 12) }
    let(:summer) { Time.utc(2026, 7, 1, 12) }

    it 'shows a daily run in UTC and Eastern Time, following daylight saving' do
      expect(described_class.describe_cron('23 10 * * *', now: winter)).to eq('Daily, 10:23 UTC (5:23 AM ET)')
      expect(described_class.describe_cron('23 10 * * *', now: summer)).to eq('Daily, 10:23 UTC (6:23 AM ET)')
    end

    it 'describes minute lists and step schedules' do
      expect(described_class.describe_cron('7,22,37,52 * * * *')).to eq('Every 15 minutes')
      expect(described_class.describe_cron('*/10 * * * *')).to eq('Every 10 minutes')
    end

    it 'falls back to the raw expression for other shapes' do
      expect(described_class.describe_cron('40 21 * * 3')).to eq('cron 40 21 * * 3')
      expect(described_class.describe_cron('5 * * * *')).to eq('cron 5 * * * *')
    end
  end

  describe '.workflows' do
    it 'reads each scheduled workflow, described ones first in config order' do
      Dir.mktmpdir do |dir|
        File.write(File.join(dir, 'a_nightly.yml'), "name: Nightly\non:\n  schedule:\n    - cron: '17 7 * * *'\n")
        File.write(File.join(dir, 'b_smoke.yml'),
                   "name: Smoke\non:\n  schedule:\n    - cron: '23 10 * * *'\n  workflow_dispatch:\n")
        File.write(File.join(dir, 'c_pr.yml'), "name: PR only\non: [pull_request]\n")
        config = File.join(dir, 'config.yml')
        File.write(config, "workflows:\n  b_smoke.yml: Smoke copy.\n")

        workflows = described_class.workflows(dir, config)

        expect(workflows.map(&:name)).to eq(%w[Smoke Nightly])
        expect(workflows.first).to have_attributes(file: 'b_smoke.yml', crons: ['23 10 * * *'], summary: 'Smoke copy.')
        expect(workflows.last.summary).to be_nil
        expect(workflows.first.schedule_label(now: Time.utc(2026, 12, 12))).to eq('Daily, 10:23 UTC (5:23 AM ET)')
      end
    end

    it 'includes the daily production smoke test from the real workflows' do
      expect(described_class.workflows.map(&:file)).to include('smoke.yml', 'monitor.yml')
    end
  end

  describe '.agent_runs' do
    it 'reads the scheduled agent runs, with optional fields left nil' do
      runs = described_class.agent_runs

      expect(runs.map(&:name)).to include('Autonomous new feature', 'Sentry auto-fix', 'Health digest')
      expect(runs.find { |run| run.name == 'Health digest' }.command).to be_nil
    end

    it 'is empty when the config file is missing' do
      expect(described_class.agent_runs('/nonexistent.yml')).to eq([])
    end
  end
end
