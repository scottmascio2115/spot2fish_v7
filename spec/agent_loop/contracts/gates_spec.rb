# frozen_string_literal: true

require 'yaml'
require_relative 'agent_docs'
require_relative '../diff_helpers'
require_relative '../../../script/agent_loop/risk_score'
require_relative '../../../script/agent_loop/migration_guard'
require_relative '../../../script/agent_loop/catch_up'
require_relative '../../../script/agent_loop/release_watch'
require_relative '../../../script/agent_loop/sentry_sync'

# The playbook tells the agents what the gate scripts do. When the two
# disagree the agent acts on the wrong one, so the numbers and words in the
# prose are read out of it here and compared with the code.
RSpec.describe 'The playbook and the gate scripts' do
  include DiffHelpers

  playbook = AgentDocs.playbook
  hard_stops = AgentLoop::RiskScore::HARD_STOPS.keys.map(&:to_s) + ['product'] # product: only the judge can see it

  def risk(files)
    AgentLoop::RiskScore.new(diff: build_diff(files), coverage: {}, repo_files: [])
  end

  describe 'hard stops' do
    it 'are the same list in the playbook, the card template, the refiner and bin/risk-score' do
      rows = AgentDocs.table(AgentDocs.section('## Hard stops')).map { |row| row.first.delete('`') }
      template = AgentDocs.read('work/cards/_template.md')[/^hard_stop: .*?only Scott decides: (.*)$/, 1].split(', ')
      refiner = AgentDocs.agent('refiner').body[/`hard_stop` \(any of (.*)\)\. Keep/, 1].scan(/`([a-z_]+)`/).flatten

      expect(rows).to match_array(hard_stops)
      expect(template).to match_array(hard_stops)
      expect(refiner).to match_array(hard_stops)
    end

    # A card steered by planted text must not be able to loosen the thing that
    # would have caught it.
    it 'cover every file the agents take orders from, every gate script and these specs' do
      scripts = AgentDocs.section('## Gate scripts').scan(%r{^\| `(bin/[a-z-]+)}).flatten.uniq
      files = AgentDocs.instructions.map(&:path) + scripts +
              scripts.flat_map { |s| AgentDocs.read(s).scan(%r{script/[a-z_]+/[a-z_]+}) }.map { |s| "#{s}.rb" } +
              AgentDocs.glob('spec/agent_loop/{contracts,scenarios}/*.{rb,yml}') +
              %w[work/strategy.md work/cards/_template.md docs/feature_flags.yml .claude/settings.json
                 .claude/hooks/session-start.sh .github/workflows/lint.yml bin/linkedin-post bin/test-hygiene
                 script/test_reliability/hygiene.rb]
      expect(scripts.size).to be >= 10

      open = files.reject do |path|
        stops = risk(path => { added: ['x'] }).hard_stops
        stops.any? { |stop| stop[:category] == :gate_integrity }
      end
      expect(open).to be_empty, "a card could change these without Scott: #{open.join(', ')}"
    end
  end

  describe 'risk tiers' do
    it 'have the points and coverage the playbook table shows' do
      rows = AgentDocs.table(playbook.body[%r{^Tiers in `bin/risk-score`.*}m])
      tiers = AgentLoop::RiskScore::TIERS
      expect(rows.map(&:first)).to eq(tiers.keys.map(&:to_s))
      expect(rows.map { |row| row[2] }).to eq(tiers.values.map { |t| "#{(t[:coverage] * 100).round}%" })
      expect(rows[0][1]).to end_with("to #{tiers[:low][:max_points]}")
      expect(rows[1][1]).to eq("#{tiers[:low][:max_points] + 1} to #{tiers[:medium][:max_points]}")
      expect(rows[2][1]).to eq("over #{tiers[:medium][:max_points]}")
    end

    it 'add up from the points the playbook lists' do
      points = playbook.prose[/^.*Points: (.*?), plus size/, 1].split(', ').to_h do |item|
        [item[/\A\D+(?= \d)/], item[/\d+\z/].to_i]
      end
      names = { 'auth' => :auth, 'spot privacy' => :spot_privacy, 'Skipper' => :skipper_ai, 'schema' => :schema,
                'config' => :config, 'feed' => :feed, 'moderation/blocks' => :moderation_blocks,
                'iOS contract' => :ios_contract, 'dependencies' => :dependencies, 'routes' => :routes,
                'jobs/mailers' => :jobs_mail, 'admin' => :admin }
      areas = AgentLoop::RiskScore::AREAS.to_h { |name, value, _| [name, value] }
      expect(points.except('raw coordinates outside `Spot`').transform_keys(&names)).to eq(areas)

      raw = risk('app/helpers/pins_helper.rb' => { added: ['spot.lat'] }).factors
      expect(raw).to include(a_hash_including(area: :raw_coordinates,
                                              points: points.fetch('raw coordinates outside `Spot`')))
    end

    it 'add the size points the playbook lists' do
      small, medium, large = playbook.prose[%r{plus size \((\d+/\d+/\d+)}, 1].split('/').map(&:to_i)
      limits = playbook.prose[%r{for more than (\d+/\d+/\d+) lines}, 1].split('/').map(&:to_i)
      size = ->(lines) { risk('app/models/tag.rb' => { added: ['x'] * lines }).structural_points }
      expect(limits.map { |limit| size.call(limit + 1) }).to eq([small, medium, large])
      expect(size.call(limits.first)).to eq(0)
    end
  end

  describe 'exit codes' do
    rows = AgentDocs.table(AgentDocs.section('## Gate scripts'))
                    .to_h { |row| [row[0][%r{bin/[a-z-]+(?: slot)?}], row[2]] }

    {
      'bin/risk-score' => AgentLoop::RiskScore::EXIT_CODES,
      'bin/migration-guard' => AgentLoop::MigrationGuard::EXIT_CODES
    }.each do |script, codes|
      it "of #{script} mean what the table says" do
        expect(rows.fetch(script)).to eq(codes.map { |verdict, code| "#{code} #{verdict}" }.join(', '))
      end
    end

    it 'of bin/risk-score are the ones the risk scorer reads' do
      expect(AgentDocs.agent('risk-scorer').body)
        .to include(AgentLoop::RiskScore::EXIT_CODES.map { |verdict, code| "#{code} #{verdict}" }.join(', '))
    end

    it 'of bin/release-watch are the ones the release-watcher acts on' do
      exits = AgentLoop::ReleaseWatch::EXIT
      code = ->(verdict) { exits.fetch(AgentLoop::ReleaseWatch::VERDICT_EXIT.fetch(verdict, :ok)) }
      prompt = AgentDocs.agent('release-watcher').body
      expect(prompt).to include("exit #{code['released']} `released`", "exit #{code['failed']} `failed`",
                                "exit #{code['timeout']} `timeout`", "exit #{exits[:blind]} `blind`")
      expect(prompt).to include("Exit #{code['healthy']} `healthy`, #{code['regressed']} `regressed`")
      expect(prompt).to match(/`regressed` \(with `reasons`\), #{code['unknown']} `unknown`/)
      expect(AgentDocs.agent('releaser').prose).to include("must say `free` (exit #{code['free']})",
                                                           "`busy` (exit #{code['busy']}) means stop")
    end

    it 'of bin/catch-up-check are the ones the resolver acts on' do
      exits = AgentLoop::CatchUp::EXIT
      expect(rows.fetch('bin/catch-up-check')).to start_with("#{exits[:clean]} clean, #{exits[:not_clean]} not clean")
      expect(AgentDocs.agent('merge-conflict-resolver').body)
        .to include("(exit #{exits[:clean]} clean, #{exits[:not_clean]} not clean")
    end
  end

  describe 'numbers' do
    settings = AgentDocs.settings
    thresholds = AgentLoop::ReleaseWatch::THRESHOLDS

    def setting(settings, name) = settings.fetch(settings.keys.find { |key| key.start_with?(name) })

    it 'of the Sentry watch are the ones bin/release-watch uses' do
      minutes = setting(settings, 'Sentry watch')[/\A(\d+) minutes/, 1].to_i
      defaults = AgentLoop::ReleaseWatch::USAGE
      expect(defaults).to include("watch <sha> --since <iso8601> [--minutes #{minutes}]", "slot [--minutes #{minutes}]")
      expect([setting(settings, 'Sentry watch'), AgentDocs.agent('release-watcher').prose])
        .to all(include("#{thresholds[:new_issue_events]}+ events or #{thresholds[:new_issue_users]}+ users",
                        "#{thresholds[:new_issues]}+ new issues"))
    end

    it 'of the daily release cap are the ones bin/release-watch uses' do
      cap = setting(settings, 'Max releases per day')[/\A(\d+)/, 1]
      expect(AgentLoop::ReleaseWatch::USAGE).to include("[--cap #{cap}]")
      expect(AgentDocs.section('## Gate scripts')).to include("[--cap #{cap}]")
    end

    it 'of the Sentry run are the ones bin/sentry-sync uses' do
      defaults = AgentLoop::SentrySync.parse([])
      expect(setting(settings, 'Max Sentry issues')).to start_with("#{defaults[:limit]} ")
      expect(setting(settings, 'Sentry soak')).to start_with("#{defaults[:soak_hours]} hours")
      expect(playbook.prose).to include("claimed more than #{defaults[:stale_days]} days ago")
    end

    it 'of the flag rollout are the ones in docs/feature_flags.yml' do
      registry = YAML.safe_load(AgentDocs.read('docs/feature_flags.yml'))
      soak = registry['soak_hours']
      skill = AgentDocs.skill('flag-rollout')
      waits = AgentDocs.table(skill.body[/^\| Stage.*/m]).to_h { |stage, _, wait| [stage, wait] }

      expect(waits.keys).to eq(registry['stages'])
      expect(waits.values_at('admins', 'pct:25')).to eq(["#{soak['admins']} hours", "#{soak['pct:25']} hours"])
      expect(setting(settings, 'Flag rollout')).to start_with("off -> admins (#{soak['admins']} h) -> " \
                                                              "pct:25 (#{soak['pct:25']} h) -> on")
      expect(skill.prose).to include("on for everyone #{registry['retire_after_days']}+ days",
                                     "off #{registry['stale_off_days']}+ days")
      expect(skill.body.delete(',')).to include("`email_budget_per_day` (#{registry['email_budget_per_day']}")
    end
  end

  describe 'limits the skills quote' do
    it 'are the ones in the code: Skipper prompt caps and the spot rounding' do
      controller = AgentDocs.read('app/controllers/ai_controller.rb')
      quoted = AgentDocs.skill('skipper-ai').body.scan(/`([A-Z_]+)` \(([\d,]+)/).to_h { |k, v| [k, v.delete(',')] }
      expect(quoted.keys).to match_array(%w[GUEST_PROMPT_LIMIT USER_PROMPT_LIMIT GLOBAL_DAILY_PROMPT_LIMIT
                                            MAX_HISTORY_MESSAGES])
      quoted.each { |name, value| expect(controller[/^\s*#{name} = ([\d_]+)/, 1].delete('_')).to eq(value), name }

      places = AgentDocs.read('app/models/spot.rb')[/APPROX_LOCATION_PRECISION = (\d+)/, 1].to_i
      step = format("%.#{places}f", 10**-places)
      expect(AgentDocs.skill('spot-privacy').body).to include("`APPROX_LOCATION_PRECISION` (#{step}°")
      expect(AgentDocs.agent('moderation-assistant').body).to include("rounded to #{step}°")
    end

    it 'has the migration guard ask for the index helpers the migration skill teaches' do
      # Read from the skill, so a helper added there and not to the guard fails.
      helpers = AgentDocs.skill('migration').body.scan(/\bbuild_\w+/).uniq
      expect(helpers).to include('build_lookup_index', 'build_unique_index')
      expect(AgentDocs.read('lib/db_integrity/safe_constraints.rb')).to include(*helpers.map { |h| "def #{h}" })
      expect(AgentDocs.agent('migration-guard').body).to include(*helpers)
    end
  end

  it 'agree on which files make a merge records only' do
    listed = playbook.prose[/every file is a loop record \((.*?)\) changes nothing/, 1].scan(%r{`(work/[^`]+)`}).flatten
    samples = listed.to_h { |path| [path, path.end_with?('/') ? "#{path}2026-12-22.md" : path.sub('*', 'S2F-001-x')] }
    records = AgentLoop::ReleaseWatch::GitRecords::RECORDS
    expect(listed.size).to eq(records.size + 3) # releases|triage|release_notes|evals share one pattern
    samples.each { |path, file| expect(records.any? { |r| r.match?(file) }).to be(true), path }
    %w[work/cards/_template.md work/strategy.md work/market/sources.yml app/models/spot.rb].each do |file|
      expect(records.any? { |r| r.match?(file) }).to be(false), file
    end
  end
end
