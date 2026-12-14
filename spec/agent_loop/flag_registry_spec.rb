# frozen_string_literal: true

require 'spec_helper'
require 'yaml'

# docs/feature_flags.yml must list exactly the flags the app reads, so the
# flag-rollout skill knows each flag's class (who may move it) and the code its
# reviewers read.
RSpec.describe 'docs/feature_flags.yml' do
  root = File.expand_path('../..', __dir__)
  registry = YAML.safe_load_file(File.join(root, 'docs/feature_flags.yml'))
  sources = Dir.glob(File.join(root, '{app,lib}/**/*.{rb,erb}'))
               .reject { |f| f.end_with?('lib/feature_flag.rb') || f.include?('/agentic_flows/') }
  read = sources.flat_map do |f|
    File.read(f).scan(/FeatureFlag\.enabled\?\(\s*:([a-z0-9_]+)|\bFLAG\s*=\s*:([a-z0-9_]+)/).flatten.compact
  end.uniq.sort

  it 'lists every flag the code reads' do
    expect(read - registry['flags'].keys).to be_empty
  end

  it 'lists no flag that no code reads' do
    expect(registry['flags'].keys - read).to be_empty
  end

  it 'gives every flag a known class, a summary and code paths that exist' do
    classes = %w[admin_only ui notify email privacy ai_spend]
    registry['flags'].each do |name, entry|
      expect(classes).to include(entry['class']), name
      expect(entry['summary'].to_s).not_to be_empty, name
      Array(entry['code']).each do |glob|
        expect(Dir.glob(File.join(root, glob))).not_to be_empty, "#{name}: #{glob} matches nothing"
      end
    end
  end

  it 'dates every flag, and gives a killed flag a date and a reason' do
    registry['flags'].each do |name, entry|
      expect(entry['added'].to_s).to match(/\A\d{4}-\d{2}-\d{2}\z/), "#{name}: added"
      expect(entry['killed'].to_s).to match(/\A\d{4}-\d{2}-\d{2}: \S/), "#{name}: killed" if entry.key?('killed')
    end
  end

  it 'sets the cleanup windows' do
    expect(registry.values_at('retire_after_days', 'stale_off_days')).to all(be_a(Integer))
  end

  it 'gives every email flag a daily volume and a first-send field' do
    registry['flags'].select { |_, e| e['class'] == 'email' }.each do |name, entry|
      expect(entry['emails_per_day']).to be_a(Integer), name
      expect(entry).to have_key('scott_approved_first_send')
    end
  end

  it 'keeps the stages in rollout order' do
    expect(registry['stages']).to eq(%w[off admins pct:25 on])
  end
end
