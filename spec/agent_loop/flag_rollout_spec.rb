# frozen_string_literal: true

require 'spec_helper'
require 'fileutils'
require 'stringio'
require 'tmpdir'
require_relative '../../script/agent_loop/flag_rollout'
require_relative '../../lib/feature_flag'

RSpec.describe AgentLoop::FlagRollout do
  let(:now) { Time.utc(2026, 12, 14, 12) }
  let(:env) { { 'HEROKU_API_KEY' => 'k' } }
  let(:cards) { Dir.mktmpdir }
  let(:approvals) { %w[will-it-break good-for-anglers] }
  let(:shots) do
    Dir.mktmpdir.tap do |dir|
      File.write(File.join(dir, 'welcome-phone.png'), 'x')
      File.write(File.join(dir, 'welcome-desktop.png'), 'x')
    end
  end
  let(:config) { {} }
  let(:list) { [release(160, 'Deploy abc1234', 3 * 3600)] }

  let(:registry_file) do
    path = File.join(Dir.mktmpdir, 'flags.yml')
    File.write(path, <<~YAML)
      stages: ["off", admins, "pct:25", "on"]
      soak_hours: { admins: 2, "pct:25": 24 }
      watch_minutes: 30
      email_budget_per_day: 1500
      retire_after_days: 3
      stale_off_days: 28
      announce_from: "2026-12-13T12:00:00Z"
      flags:
        stats: { class: admin_only, added: "2026-12-10" }
        card: { class: ui, added: "2026-12-10" }
        map: { class: privacy, added: "2026-12-10" }
        recap: { class: email, added: "2026-12-10", emails_per_day: 50, scott_approved_first_send: null }
        notice: { class: email, added: "2026-12-10", emails_per_day: 100, scott_approved_first_send: "2026-12-14" }
        blast: { class: email, added: "2026-12-10", emails_per_day: 1450, scott_approved_first_send: "2026-12-14" }
        old: { class: ui, added: "2026-11-01" }
        dead: { class: ui, added: "2026-11-01", killed: "2026-12-12: kill rule, no movement" }
    YAML
    path
  end

  let(:fake_http) do
    Class.new do
      attr_reader :calls, :routes

      def initialize
        @calls = []
        @routes = {}
      end

      def on(fragment, status, payload) = (@routes[fragment] = [status, payload])

      def call(method, url, body: nil, **)
        @calls << [method, url, body]
        key = @routes.keys.select { |k| url.include?(k) }.max_by(&:size)
        return [404, 'no route'] unless key

        status, payload = @routes[key]
        [status, payload.is_a?(String) ? payload : JSON.generate(payload)]
      end
    end.new
  end

  def release(version, description, age_seconds, current: false)
    { 'version' => version, 'status' => 'succeeded', 'current' => current, 'slug' => { 'id' => 'slug1' },
      'created_at' => (now - age_seconds).iso8601, 'description' => description }
  end

  def rollout(with_env = env)
    stub_heroku
    described_class.new(registry: registry_file, cards: cards, env: with_env, http: fake_http,
                        sleeper: ->(_) {}, clock: -> { now })
  end

  def stub_heroku
    list.first['current'] = true
    fake_http.on('/releases', 200, list)
    fake_http.on("/releases/#{list.first['version']}/config-vars", 200, config)
    fake_http.on('/config-vars', 200, {})
    fake_http.on('/slugs/slug1', 200, { 'commit' => 'abc1234def' })
  end

  def patches = fake_http.calls.filter_map { |m, _, body| JSON.parse(body) if m == :patch }

  it 'builds the same env key as FeatureFlag' do
    %w[tide_times welcome-back a1].each do |name|
      expect(described_class::FeatureFlagKey.key(name)).to eq(FeatureFlag.key(name))
    end
  end

  describe '#advance' do
    it 'moves a ui flag from off to admins and hands back the watch command' do
      result = rollout.advance('card', approved_by: approvals)
      expect(result).to include('verdict' => 'advanced', 'from' => 'off', 'to' => 'admins')
      expect(result['watch']).to eq("bin/release-watch watch abc1234def --since #{now.iso8601} --minutes 30")
      expect(patches).to eq([{ 'FEATURE_CARD' => 'admins' }])
    end

    it 'moves admins to pct:25 after the 2-hour soak, then on after 24 hours' do
      list.unshift(release(161, 'Set FEATURE_CARD config vars', 3 * 3600))
      config['FEATURE_CARD'] = 'admins'
      expect(rollout.advance('card', approved_by: approvals, screenshots: shots)).to include('to' => 'pct:25')

      list.replace([release(162, 'Set FEATURE_CARD config vars', 25 * 3600)])
      config['FEATURE_CARD'] = 'pct:25'
      expect(rollout.advance('card', approved_by: approvals, screenshots: shots)).to include('to' => 'on')
    end

    it 'holds a step that reaches members until the anglers review has phone and desktop shots' do
      list.replace([release(161, 'Set FEATURE_CARD config vars', 3 * 3600)])
      config['FEATURE_CARD'] = 'admins'
      expect(rollout.advance('card', approved_by: approvals)['reasons'])
        .to eq(["pct:25 reaches members: needs the anglers review's phone and desktop screenshots " \
                '(--screenshots DIR)'])

      File.delete(File.join(shots, 'welcome-desktop.png'))
      expect(rollout.advance('card', approved_by: approvals, screenshots: shots)['reasons'])
        .to eq(['pct:25 reaches members: needs the anglers review\'s desktop screenshots (--screenshots DIR)'])
      expect(patches).to be_empty
    end

    it 'needs no screenshots to reach admins, or for an admin-only flag' do
      expect(rollout.advance('card', approved_by: approvals)).to include('to' => 'admins')
      expect(rollout.advance('stats', approved_by: approvals)).to include('to' => 'on')
    end

    it 'waits while the flag is soaking' do
      list.replace([release(161, 'Set FEATURE_CARD config vars', 3600)])
      config['FEATURE_CARD'] = 'admins'
      result = rollout.advance('card', approved_by: approvals)
      expect(result['verdict']).to eq('blocked')
      expect(result['reasons']).to include(start_with('soaking at admins until'))
      expect(patches).to be_empty
    end

    it 'waits while another release or flag change is in its watch' do
      list.unshift(release(161, 'Deploy def5678', 10 * 60))
      result = rollout.advance('card', approved_by: approvals)
      expect(result['reasons']).to eq(['release v161 (Deploy def5678) is still in its watch'])
    end

    it 'waits during a release freeze' do
      File.write(File.join(cards, 'S2F-001.md'), "---\nstatus: rolled_back\n---\n")
      expect(rollout.advance('card',
                             approved_by: approvals)['reasons']).to eq(['release freeze: a card is rolled_back'])
    end

    it 'takes an admin-only flag straight to on' do
      expect(rollout.advance('stats', approved_by: approvals)).to include('from' => 'off', 'to' => 'on')
    end

    it 'never moves a privacy flag' do
      result = rollout.advance('map', approved_by: approvals)
      expect(result).to include('verdict' => 'needs_scott', 'reasons' => ["privacy flags are Scott's to move"])
      expect(patches).to be_empty
    end

    it "lets an email flag reach admins but not members before Scott's first-send OK" do
      expect(rollout.advance('recap', approved_by: approvals)).to include('to' => 'admins')

      list.replace([release(161, 'Set FEATURE_RECAP config vars', 3 * 3600)])
      config['FEATURE_RECAP'] = 'admins'
      result = rollout.advance('recap', approved_by: approvals)
      expect(result['verdict']).to eq('needs_scott')
      expect(result['reasons']).to eq(['first real send to members needs Scott (scott_approved_first_send is empty)'])
    end

    it 'stops an email flag that would pass the daily email budget' do
      config.merge!('FEATURE_NOTICE' => 'on', 'FEATURE_BLAST' => 'admins')
      list.replace([release(161, 'Set FEATURE_BLAST config vars', 3 * 3600)])
      result = rollout.advance('blast', approved_by: approvals, screenshots: shots)
      expect(result['reasons']).to eq(['1550 emails a day would pass the 1500/day budget'])
    end

    it 'needs both reviewers' do
      expect { rollout.advance('card', approved_by: ['will-it-break']) }
        .to raise_error(ArgumentError, /missing: good-for-anglers/)
    end

    it 'refuses a flag missing from the registry, and one already on' do
      expect { rollout.advance('nope', approved_by: approvals) }.to raise_error(ArgumentError, /not in/)
      config['FEATURE_CARD'] = 'on'
      expect(rollout.advance('card', approved_by: approvals)['reasons']).to eq(['already on for everyone'])
    end
  end

  describe '#back' do
    it 'steps one stage down, and removes the var at off' do
      config['FEATURE_CARD'] = 'pct:25'
      expect(rollout.back('card')).to include('verdict' => 'stepped_back', 'from' => 'pct:25', 'to' => 'admins')
      config['FEATURE_CARD'] = 'admins'
      expect(rollout.back('card')).to include('to' => 'off')
      expect(patches).to eq([{ 'FEATURE_CARD' => 'admins' }, { 'FEATURE_CARD' => nil }])
    end

    it 'takes an admin-only flag straight off, and does nothing when already off' do
      config['FEATURE_STATS'] = 'on'
      expect(rollout.back('stats')).to include('to' => 'off')
      config.delete('FEATURE_STATS')
      expect(rollout.back('stats')['verdict']).to eq('blocked')
    end
  end

  describe '#status' do
    it 'lists every flag with its stage, next step and what holds it' do
      config['FEATURE_CARD'] = 'admins'
      list.unshift(release(161, 'Set FEATURE_CARD config vars', 600))
      flags = rollout.status['flags']
      expect(flags['card']).to include('stage' => 'admins', 'next' => 'pct:25', 'needs_scott' => [])
      expect(flags['card']['waits']).to include(start_with('soaking'), start_with('release v161'))
      expect(flags['card']['changed_at']).to eq((now - 600).iso8601)
      expect(flags['map']['needs_scott']).to eq(["privacy flags are Scott's to move"])
      expect(flags['stats']).to include('stage' => 'off', 'next' => 'on')
    end

    it 'reads the stage from the live release, not the config-vars endpoint' do
      config['FEATURE_CARD'] = 'pct:25'
      expect(rollout.status['flags']['card']['stage']).to eq('pct:25')
    end
  end

  describe '#cleanup' do
    it 'retires a flag on for everyone for 3 days, and not before' do
      config['FEATURE_CARD'] = 'on'
      list.unshift(release(161, 'Set FEATURE_CARD config vars', 4 * 86_400))
      expect(rollout.cleanup['flags']['card']['cleanup'])
        .to eq('action' => 'retire', 'why' => 'on for everyone for 4 days')

      list.replace([release(162, 'Set FEATURE_CARD config vars', 86_400)])
      expect(rollout.cleanup['flags']).not_to have_key('card')
    end

    it 'counts from the added date when the change is older than the release history' do
      config['FEATURE_STATS'] = 'on'
      expect(rollout.cleanup['flags']['stats']['cleanup']['action']).to eq('retire')
    end

    it 'removes a killed flag and calls an old untouched off flag stale' do
      flags = rollout.cleanup['flags']
      expect(flags['dead']['cleanup']).to eq('action' => 'remove', 'why' => 'killed 2026-12-12: kill rule, no movement')
      expect(flags['old']['cleanup']).to eq('action' => 'stale', 'why' => 'off for 43 days with no kill decision')
      expect(flags.keys).to contain_exactly('dead', 'old')
    end
  end

  describe '#announce' do
    let(:drafts) { Dir.mktmpdir }

    def turned_on(name, age_seconds)
      config["FEATURE_#{name.upcase}"] = 'on'
      list << release(200 - list.size, "Set FEATURE_#{name.upcase} config vars", age_seconds)
    end

    def due(with = rollout) = with.announce(drafts: drafts)['flags'].keys

    it 'lists the member features that reached everyone, oldest first' do
      turned_on('card', 2 * 3600)
      turned_on('notice', 5 * 3600)
      expect(rollout.announce(drafts: drafts)['flags'])
        .to eq('notice' => { 'class' => 'email', 'changed_at' => (now - (5 * 3600)).iso8601 },
               'card' => { 'class' => 'ui', 'changed_at' => (now - (2 * 3600)).iso8601 })
      expect(due).to eq(%w[notice card])
    end

    it 'includes a privacy feature Scott turned on himself' do
      turned_on('map', 2 * 3600)
      expect(due).to eq(%w[map])
    end

    it 'leaves out admin-only flags, and features that are not on for everyone' do
      turned_on('stats', 2 * 3600)
      turned_on('card', 2 * 3600)
      config['FEATURE_CARD'] = 'pct:25'
      expect(due).to be_empty
    end

    it 'leaves out features that were on before Scott asked, and killed ones' do
      turned_on('card', 25 * 3600)
      turned_on('dead', 2 * 3600)
      config['FEATURE_OLD'] = 'on' # older than the release history
      expect(due).to be_empty
    end

    it 'waits for the 30-minute watch, because a red one turns the flag back' do
      turned_on('card', (30 * 60) - 1)
      expect(due).to be_empty
      list.last['created_at'] = (now - (30 * 60)).iso8601
      expect(due).to eq(%w[card])
    end

    it 'stops listing a feature once its post is drafted or it was judged too small' do
      turned_on('card', 2 * 3600)
      turned_on('notice', 2 * 3600)
      FileUtils.mkdir_p([File.join(drafts, 'card'), File.join(drafts, 'notice')])
      File.write(File.join(drafts, 'card', 'card.mp4'), 'x')
      expect(due).to contain_exactly('card', 'notice')

      File.write(File.join(drafts, 'card', 'post.md'), 'x')
      File.write(File.join(drafts, 'notice', 'skipped.md'), 'x')
      expect(due).to be_empty
    end

    it 'refuses a folder that is not there, which would list finished features again' do
      [nil, File.join(drafts, 'gone')].each do |folder|
        expect { rollout.announce(drafts: folder) }.to raise_error(ArgumentError, /existing --drafts folder/)
      end
    end
  end

  describe '.cli' do
    def run(*argv, with: rollout)
      out = StringIO.new
      code = described_class.cli(argv, out: out, rollout: with)
      [code, out.string.empty? ? nil : JSON.parse(out.string)]
    end

    it 'exits 0 when advanced, 1 when blocked and 2 when it needs Scott' do
      expect(run('advance', 'card', '--approved-by', 'will-it-break,good-for-anglers', '--screenshots', shots).first)
        .to eq(0)
      list.unshift(release(161, 'Deploy x', 60))
      expect(run('advance', 'card', '--approved-by', 'will-it-break,good-for-anglers', with: rollout).first).to eq(1)
      expect(run('advance', 'map', '--approved-by', 'will-it-break,good-for-anglers', with: rollout).first).to eq(2)
    end

    it 'runs announce with its folder, and calls it a usage error without one' do
      expect(run('announce', '--drafts', Dir.mktmpdir)).to match([0, a_hash_including('verdict' => 'announce')])
      expect { expect(run('announce', with: rollout).first).to eq(64) }.to output(/existing --drafts folder/).to_stderr
    end

    it 'runs status, cleanup and back' do
      expect(run('status').last['verdict']).to eq('status')
      expect(run('cleanup', with: rollout).last['verdict']).to eq('cleanup')
      config['FEATURE_CARD'] = 'admins'
      expect(run('back', 'card', with: rollout).first).to eq(0)
    end

    it 'exits 3 without a Heroku key and 64 on bad usage' do
      expect(run('status', with: rollout({})).first).to eq(3)
      expect { expect(run('frobnicate').first).to eq(64) }.to output(%r{usage: bin/flag}).to_stderr
      expect { expect(run('advance', 'card', '--bogus').first).to eq(64) }.to output(/unknown option/).to_stderr
    end

    it 'reports a Heroku error' do
      r = rollout
      fake_http.on('/releases', 500, 'boom')
      code, body = run('status', with: r)
      expect([code, body['verdict']]).to eq([1, 'error'])
    end
  end
end
