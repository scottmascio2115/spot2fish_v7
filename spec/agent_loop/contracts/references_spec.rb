# frozen_string_literal: true

require 'json'
require_relative 'agent_docs'

# A prompt that names a file, a command or an option that is gone sends an
# agent off to guess. Everything the instructions point at has to exist.
RSpec.describe 'What the agent instructions point at' do
  docs = AgentDocs.instructions
  # Written at run time and never committed (.gitignore), or given by Scott.
  created_later = %r{\Awork/(feedback|moderation|metrics|flag-reviews)(/|\z)}
  examples = %w[spec/path/to_spec.rb work/cards/S2F-007-x.md app/lib/spec public/SEO public/chronological e2e/smoke]

  docs.each do |doc|
    it "#{doc.path}: every file and folder it names exists" do
      tops = %w[.claude .github app bin config db docs e2e e2e-visual lib script spec work content public ios]
      paths = doc.body.scan(%r{(?<![\w/.<-])((?:#{Regexp.union(tops).source})/[\w./*{}<>,+-]+)}).flatten
                 .map { |path| path.sub(/[.,:]+\z/, '') }.uniq
      missing = paths.reject do |path|
        path.match?(/[<{]/) || path.include?('...') || examples.include?(path) || path.match?(created_later) ||
          Dir.glob(path.delete_suffix('/'), File::FNM_DOTMATCH, base: AgentDocs::ROOT).any?
      end
      expect(missing).to be_empty
    end
  end

  # The option strings each script's own parser accepts.
  def accepted_options(script)
    source = File.read(File.join(AgentDocs::ROOT, script), encoding: Encoding::UTF_8)
    source += source.scan(%r{script/[a-z_]+/[a-z_]+}).uniq
                    .map { |file| AgentDocs.read("#{file}.rb") }.join
    source.scan(/["'](--?[a-z][a-z-]*)/).flatten
  end

  gate_scripts = %w[agent-scenarios app-map catch-up-check changed-lines-coverage flag linkedin-post migration-guard mutation-test
                    release-watch risk-score sentry-sync spec-for tests-accompany-code untrusted-scan verify]
                 .map do |name|
    "bin/#{name}"
  end

  gate_scripts.each do |script|
    it "#{script}: accepts every option and subcommand the instructions use" do
      uses = docs.flat_map do |doc|
        AgentDocs.commands(doc).select { |s, _| s == script }.map { |_, rest| [doc.path, rest] }
      end
      expect(uses).not_to be_empty

      options = accepted_options(script)
      uses.each do |path, rest|
        unknown = rest.scan(/(?<![\w-])--[a-z][a-z-]*/) - options
        expect(unknown).to be_empty, "#{path}: `#{script} #{rest}` uses #{unknown.join(', ')}"
      end
    end
  end

  { 'release-watch' => 'release_watch', 'flag' => 'flag_rollout', 'sentry-sync' => 'sentry_sync',
    'linkedin-post' => 'linkedin', 'app-map' => 'app_map',
    'agent-scenarios' => 'scenarios' }.each do |script, file|
    it "bin/#{script}: has every subcommand the instructions use" do
      known = AgentDocs.read("script/agent_loop/#{file}.rb").scan(/^\s*when '([a-z][a-z-]*)'/).flatten
      used = docs.flat_map do |doc|
        AgentDocs.commands(doc).select { |s, _| s == "bin/#{script}" }.filter_map do |_, rest|
          rest[/\A[a-z][a-z-]*(?:\\?\|[a-z-]+)*/]&.split(/\\?\|/)
        end
      end
      expect(used.flatten.uniq - known).to be_empty
    end
  end

  it 'names yarn scripts and rake tasks that exist' do
    scripts = JSON.parse(AgentDocs.read('package.json'))['scripts'].keys + %w[install audit outdated vitest]
    tasks = AgentDocs.glob('lib/tasks/**/*.rake').flat_map do |file|
      AgentDocs.read(file).scan(/^\s*(?:task|namespace)[ (]:?"?'?([a-z_]+)/).flatten
    end
    docs.each do |doc|
      yarn = doc.body.scan(/`yarn (?:-s )?([a-z][a-z:]*)/).flatten
      expect(yarn - scripts).to be_empty, "#{doc.path}: yarn #{yarn - scripts}"
      rake = doc.body.scan(/\brake ([a-z_]+(?::[a-z_]+)+)/).flatten.flat_map { |t| t.split(':') }
      expect(rake - tasks).to be_empty, "#{doc.path}: rake #{rake - tasks}"
    end
  end

  it 'sends agents only to playbook steps and rules that exist' do
    steps = AgentDocs.playbook.body.scan(/^### (?:GATE )?(\d[a-z]?)\b/).flatten +
            AgentDocs.playbook.body.scan(/^\*\*([a-z])\. /).flatten.map { |letter| "1#{letter}" }
    rules = AgentDocs.section('## Ground rules').scan(/^(\d+)\. /).flatten
    (AgentDocs.agents + [AgentDocs.skill('feature-loop'), AgentDocs.playbook]).each do |doc|
      cited = doc.prose.scan(/(?:agent_workflow\.md`?,? \(?|\()(?:step) (\d[a-z]?)\b/).flatten
      expect(cited - steps).to be_empty, "#{doc.path}: step #{cited - steps}"
      cited_rules = doc.prose.scan(/\brule (\d+)\b/).flatten
      expect(cited_rules - rules).to be_empty, "#{doc.path}: rule #{cited_rules - rules}"
    end
  end

  it 'lists only real agents in the public list of scheduled runs' do
    runs = YAML.safe_load(AgentDocs.read('config/agentic_flow.yml'))['agent_runs']
    expect(runs.flat_map { |run| run['agents'].to_a }.uniq - AgentDocs.agents.map(&:name)).to be_empty
  end
end
