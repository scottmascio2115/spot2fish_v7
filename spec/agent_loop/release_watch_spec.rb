# frozen_string_literal: true

require 'spec_helper'
require 'fileutils'
require 'stringio'
require 'tmpdir'
require_relative '../../script/agent_loop/release_watch'

RSpec.describe AgentLoop::ReleaseWatch do
  let(:sha) { 'abc1234def5678abc1234def5678abc1234def56' }
  let(:old_sha) { '0000000aaaaaaa0000000aaaaaaa0000000aaaaa' }
  let(:env) do
    { 'HEROKU_API_KEY' => 'k', 'SENTRY_AUTH_TOKEN' => 't', 'SENTRY_ORG' => 'org', 'SENTRY_PROJECT' => 'proj' }
  end
  let(:start) { Time.utc(2026, 12, 12, 18) }
  let(:clock) { [start] }
  let(:sleeper) { ->(s) { clock[0] += s } }

  # Answers by URL substring; a value that is an Array of responses is served
  # in order (the last one repeats), so a poll can see Heroku change.
  let(:fake_http) do
    Class.new do
      attr_reader :calls, :routes

      def initialize
        @calls = []
        @routes = {}
      end

      def on(fragment, *responses) = (@routes[fragment] = responses)

      def call(method, url, headers: {}, body: nil)
        @calls << [method, url, body, headers]
        key = @routes.keys.select { |k| url.include?(k) }.max_by(&:size)
        return [404, 'no route'] unless key

        queue = @routes[key]
        status, payload = queue.size > 1 ? queue.shift : queue.first
        [status, payload.is_a?(String) ? payload : JSON.generate(payload)]
      end
    end.new
  end

  def watcher(with_env = env)
    described_class.new(env: with_env, http: fake_http, sleeper: sleeper, clock: -> { clock[0] })
  end

  def release(version, slug, status: 'succeeded', current: false)
    { 'version' => version, 'status' => status, 'current' => current, 'slug' => { 'id' => slug },
      'created_at' => start.iso8601, 'description' => "Deploy #{slug}" }
  end

  def slugs
    fake_http.on('/slugs/new', [200, { 'commit' => sha }])
    fake_http.on('/slugs/old', [200, { 'commit' => old_sha }])
  end

  describe '#check' do
    it 'names every missing credential' do
      result = watcher({ 'SENTRY_AUTH_TOKEN' => 't' }).check
      expect(result['missing']).to eq(%w[HEROKU_API_KEY SENTRY_ORG SENTRY_PROJECT])
      expect(result['capabilities']['heroku']['ready']).to be(false)
    end
  end

  describe '#released' do
    before { slugs }

    it 'waits for the merged commit to become the current release and names the rollback target' do
      fake_http.on('/releases',
                   [200, [release(41, 'old', current: true)]],
                   [200, [release(42, 'new', status: 'pending'), release(41, 'old', current: true)]],
                   [200, [release(42, 'new', current: true), release(41, 'old')]])
      result = watcher.released(sha, wait_minutes: 10, poll_seconds: 30)
      expect(result).to include('verdict' => 'released', 'version' => 42, 'commit' => sha)
      expect(result['previous']).to eq('version' => 41, 'commit' => old_sha)
      expect(clock[0]).to eq(start + 60)
      expect(fake_http.calls.first[3]).to include('Accept-Encoding' => 'identity')
    end

    it 'stops at once when the release of that commit failed (release phase)' do
      fake_http.on('/releases', [200, [release(42, 'new', status: 'failed'), release(41, 'old', current: true)]])
      result = watcher.released(sha[0, 7])
      expect(result['verdict']).to eq('failed')
      expect(result['previous']['version']).to eq(41)
    end

    it 'times out when Heroku never releases it (CI red on main, or the build failed)' do
      fake_http.on('/releases', [200, [release(41, 'old', current: true)]])
      result = watcher.released(sha, wait_minutes: 2, poll_seconds: 60)
      expect(result['verdict']).to eq('timeout')
      expect(result['live']['commit']).to eq(old_sha)
    end

    it 'refuses anything that is not a sha' do
      expect { watcher.released('main; rm -rf /') }.to raise_error(ArgumentError)
    end
  end

  describe '#current' do
    it 'reports the live release with its commit' do
      slugs
      fake_http.on('/releases', [200, [release(42, 'new'), release(41, 'old', current: true)]])
      expect(watcher.current).to include('version' => 41, 'commit' => old_sha, 'current' => true)
    end
  end

  describe '#rollback and #flag_off' do
    it 'rolls back to a release version' do
      fake_http.on('/releases', [201, { 'version' => 43 }])
      expect(watcher.rollback('41')).to include('verdict' => 'rolled_back', 'to' => 41, 'release' => 43)
      method, url, body = fake_http.calls.last
      expect([method, url, JSON.parse(body)]).to eq(
        [:post, 'https://api.heroku.com/apps/integration-spot2fish/releases', { 'release' => '41' }]
      )
    end

    it 'turns a feature flag off by removing its config var' do
      fake_http.on('/config-vars', [200, {}])
      expect(watcher.flag_off('tide times')).to include('flag' => 'FEATURE_TIDE_TIMES')
      expect(JSON.parse(fake_http.calls.last[2])).to eq('FEATURE_TIDE_TIMES' => nil)
    end

    it 'rejects a version that is not a number' do
      expect { watcher.rollback('v41') }.to raise_error(ArgumentError)
    end
  end

  describe '#watch' do
    def issue(id, first_seen:, count: 1, users: 0, substatus: 'new')
      { 'id' => id, 'shortId' => "S-#{id}", 'title' => "Boom #{id}", 'firstSeen' => first_seen.iso8601,
        'count' => count.to_s, 'userCount' => users, 'substatus' => substatus }
    end

    it 'stays healthy through the window when nothing new shows up' do
      fake_http.on('/issues/', [200, []])
      result = watcher.watch(sha, since: start.iso8601, minutes: 30, interval_seconds: 120)
      expect(result).to include('verdict' => 'healthy', 'checks' => 16)
      expect(fake_http.calls.first[1]).to include(CGI.escape("release:#{sha}"))
    end

    it 'regresses on a loud new issue in this release' do
      fake_http.on('/issues/', [200, [issue(1, first_seen: start + 60, count: 9, users: 1)]])
      result = watcher.watch(sha, since: start.iso8601)
      expect(result['verdict']).to eq('regressed')
      expect(result['reasons']).to eq(['new issue S-1: Boom 1 (9 events, 1 users)'])
    end

    it 'regresses when a resolved issue comes back' do
      fake_http.on('/issues/', [200, [issue(2, first_seen: start - 86_400, count: 1, substatus: 'regressed')]])
      reasons = watcher.watch(sha, since: start.iso8601)['reasons']
      expect(reasons).to eq(['regressed issue S-2: Boom 2 is back in this release'])
    end

    it 'regresses on many quiet new issues, and ignores old ongoing ones' do
      quiet = (1..3).map { |n| issue(n, first_seen: start + n) }
      fake_http.on('/issues/', [200, quiet + [issue(9, first_seen: start - 600, count: 50, substatus: 'ongoing')]])
      expect(watcher.watch(sha, since: start.iso8601)['reasons']).to eq(['3 new issues since the release went live'])
    end

    it 'gives up as unknown, not regressed, when Sentry cannot be read' do
      fake_http.on('/issues/', [401, 'nope'])
      result = watcher.watch(sha, since: start.iso8601, minutes: 30)
      expect(result['verdict']).to eq('unknown')
      expect(result['checks']).to eq(3)
    end
  end

  describe '#slot' do
    # start is 2026-12-12 18:00 UTC = 13:00 US Eastern (EST, UTC-5).
    def rel(version, slug, minutes_ago, description, status: 'succeeded')
      { 'version' => version, 'status' => status, 'current' => version == 50, 'slug' => { 'id' => slug },
        'created_at' => (clock[0] - (minutes_ago * 60)).iso8601, 'description' => description }
    end

    let(:not_records) { ->(_commit) { false } }

    before { slugs }

    it 'is free when the newest release is older than the watch and the cap is not reached' do
      fake_http.on('/releases', [200, [rel(50, 'new', 45, 'Deploy abc1234'), rel(49, 'old', 120, 'Deploy 0000000')]])
      result = watcher.slot(minutes: 30, cap: 6, records_only: not_records)
      expect(result).to include('verdict' => 'free', 'minutes_since_newest' => 45)
      expect(result['code_releases_today_et'].size).to eq(2)
      expect(fake_http.calls.first[3]).to include('Range' => 'version ..; order=desc, max=50')
    end

    it 'is busy while a flag change (a config-var release) is still inside its watch' do
      fake_http.on('/releases', [200, [rel(50, 'new', 10, 'Set FEATURE_SPOT_PATTERNS config vars'),
                                       rel(49, 'new', 90, 'Deploy abc1234')]])
      result = watcher.slot(minutes: 30, cap: 6, records_only: not_records)
      expect(result['verdict']).to eq('busy')
      expect(result['reason']).to include('v50', 'FEATURE_SPOT_PATTERNS', '10 min ago')
    end

    it 'is busy while a release is still pending' do
      fake_http.on('/releases', [200, [rel(50, 'new', 60, 'Deploy abc1234', status: 'pending')]])
      expect(watcher.slot(records_only: not_records)['reason']).to include('still being made')
    end

    it 'counts only code deploys since midnight US Eastern, and not records-only ones, toward the cap' do
      today = (1..6).map { |i| rel(50 - i + 1, 'new', 40 + i, "Deploy c#{i}") }
      yesterday = rel(44, 'old', (13 * 60) + 5, 'Deploy y1') # 23:55 Eastern the day before
      config = rel(43, 'old', 50, 'Set FEATURE_X config vars')
      fake_http.on('/releases', [200, today + [config, yesterday]])
      full = watcher.slot(cap: 6, records_only: not_records)
      expect(full).to include('verdict' => 'busy')
      expect(full['reason']).to include('6 of 6 code releases')
      records = ->(commit) { commit == sha }
      expect(watcher.slot(cap: 6, records_only: records)).to include('verdict' => 'free')
    end

    it 'uses daylight time in summer' do
      clock[0] = Time.utc(2026, 7, 1, 4, 30) # 00:30 EDT on July 1
      fake_http.on('/releases', [200, [rel(50, 'new', 20, 'Deploy abc1234'), rel(49, 'old', 40, 'Deploy 0000000')]])
      result = watcher.slot(records_only: not_records)
      expect(result['code_releases_today_et'].map { |r| r['version'] }).to eq([50]) # v49 was 23:50 EDT June 30
    end

    it 'exits 2 when busy and 0 when free' do
      out = StringIO.new
      fake_http.on('/releases', [200, [rel(50, 'new', 5, 'Deploy abc1234')]])
      expect(described_class.cli(%w[slot --minutes 30 --cap 6], out: out, watcher: watcher)).to eq(2)
      fake_http.on('/releases', [200, [rel(50, 'new', 31, 'Deploy abc1234')]])
      expect(described_class.cli(%w[slot --minutes 30 --cap 6], out: out, watcher: watcher)).to eq(0)
    end
  end

  describe AgentLoop::ReleaseWatch::GitRecords do
    let(:repo) { Dir.mktmpdir }

    after { FileUtils.rm_rf(repo) }

    def commit(files)
      files.each do |f|
        FileUtils.mkdir_p(File.dirname(File.join(repo, f)))
        File.write(File.join(repo, f), "#{f} #{rand}\n")
      end
      system('git', '-C', repo, 'add', '-A', exception: true)
      system('git', '-C', repo, '-c', 'user.name=t', '-c', 'user.email=t@example.com', 'commit', '-qm', 'c',
             exception: true)
      IO.popen(['git', '-C', repo, 'rev-parse', 'HEAD'], &:read).strip
    end

    before { system('git', 'init', '-q', repo, exception: true) }

    it 'is true only when every changed file is a loop record' do
      commit(['README.md'])
      records = commit(['work/decisions.md', 'work/cards/S2F-001-x.md', 'work/releases/2026-12-16.md'])
      template = commit(['work/cards/_template.md'])
      code = commit(['work/ideas.md', 'app/models/user.rb'])
      checker = described_class.new(repo: repo)
      expect(checker.call(records)).to be(true)
      expect(checker.call(template)).to be(false)
      expect(checker.call(code)).to be(false)
      expect(checker.call('')).to be(false)
      expect(checker.call('f' * 40)).to be(false)
    end
  end

  describe '.cli' do
    let(:out) { StringIO.new }

    it 'exits 3 and lists what is missing when blind' do
      code = described_class.cli(%W[released #{sha}], out: out, watcher: watcher({}))
      expect(code).to eq(3)
      expect(JSON.parse(out.string)).to include('verdict' => 'blind', 'missing' => ['HEROKU_API_KEY'])
    end

    it 'exits 1 on a regression and 0 when healthy' do
      fake_http.on('/issues/', [200, []])
      args = %W[watch #{sha} --since #{start.iso8601} --minutes 0]
      expect(described_class.cli(args.dup, out: out, watcher: watcher)).to eq(0)
      fake_http.on('/issues/',
                   [200, [{ 'id' => 1, 'firstSeen' => start.iso8601, 'count' => '1', 'substatus' => 'regressed' }]])
      expect(described_class.cli(args.dup, out: out, watcher: watcher)).to eq(1)
    end

    it 'exits 2 on a timeout, 3 from check when anything is missing, 64 on bad usage' do
      slugs
      fake_http.on('/releases', [200, [release(41, 'old', current: true)]])
      expect(described_class.cli(%W[released #{sha} --wait-minutes 0], out: out, watcher: watcher)).to eq(2)
      expect(described_class.cli(%w[check], out: out, watcher: watcher({}))).to eq(3)
      expect { expect(described_class.cli(%w[deploy], out: out, watcher: watcher)).to eq(64) }
        .to output(/unknown command "deploy"/).to_stderr
    end

    it 'reports an API error as exit 1' do
      fake_http.on('/releases', [500, 'down'])
      expect(described_class.cli(%w[current], out: out, watcher: watcher)).to eq(1)
      expect(JSON.parse(out.string)['error']).to include('returned 500')
    end
  end
end
