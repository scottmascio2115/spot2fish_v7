# frozen_string_literal: true

require 'spec_helper'
require 'stringio'
require_relative '../../script/agent_loop/release_watch'

RSpec.describe AgentLoop::ReleaseWatch do
  # Records requests and answers from a queue keyed by URL substring.
  let(:http) do
    Class.new do
      attr_reader :calls

      def initialize
        @calls = []
        @routes = []
      end

      def on(match, *responses) = @routes << [match, responses]

      def call(method, url, headers: {}, body: nil)
        @calls << { method: method, url: url, headers: headers, body: body }
        _, responses = @routes.find { |m, _| url.include?(m) } || [nil, [[404, '{}']]]
        responses.size > 1 ? responses.shift : responses.first
      end
    end.new
  end
  let(:now) { [Time.utc(2027, 1, 1, 12, 0, 0)] }
  let(:full_env) do
    { 'HEROKU_API_KEY' => 'k', 'SENTRY_AUTH_TOKEN' => 't', 'SENTRY_ORG' => 'o', 'SENTRY_PROJECT' => 'p',
      'SMOKE_BASE_URL' => 'https://app.example.com' }
  end

  def watcher(env)
    described_class.new(env: env, http: http, sleeper: ->(s) { now[0] += s }, clock: -> { now[0] })
  end

  describe '#check' do
    it 'names every missing credential and is not autonomous without them' do
      r = watcher({}).check
      expect(r[:autonomous]).to be(false)
      expect(r[:missing]).to contain_exactly('HEROKU_API_KEY', 'SENTRY_AUTH_TOKEN', 'SENTRY_ORG', 'SENTRY_PROJECT',
                                             'SMOKE_BASE_URL')
      expect(r[:app]).to eq('integration-spot2fish')
    end

    it 'is autonomous with all of them' do
      expect(watcher(full_env).check[:autonomous]).to be(true)
    end
  end

  describe '#deploy' do
    it 'builds the commit from its GitHub tarball and waits for the build' do
      http.on('/releases', [200, '[{"version":41}]'])
      http.on('/builds/b1', [200, '{"id":"b1","status":"succeeded"}'])
      http.on('/builds', [201, '{"id":"b1","status":"pending"}'])
      r = watcher(full_env).deploy('abc123', poll_seconds: 1)
      expect(r).to include(status: 'succeeded', previous_release: 41, sha: 'abc123')
      post = http.calls.find { |c| c[:method] == :post }
      expect(JSON.parse(post[:body]).dig('source_blob', 'url')).to end_with('/archive/abc123.tar.gz')
      expect(post[:headers]['Authorization']).to eq('Bearer k')
    end

    it 'refuses without a Heroku key' do
      expect { watcher({}).deploy('abc') }.to raise_error(described_class::MissingCredentials, /HEROKU_API_KEY/)
    end
  end

  describe '#flag and #rollback' do
    it 'sets and clears a feature flag config var' do
      http.on('/config-vars', [200, '{}'])
      expect(watcher(full_env).flag('tide times', 'admins')).to eq(flag: 'FEATURE_TIDE_TIMES', value: 'admins')
      watcher(full_env).flag('tide_times', 'off')
      expect(JSON.parse(http.calls.last[:body])).to eq('FEATURE_TIDE_TIMES' => nil)
    end

    it 'rolls back to a release version' do
      http.on('/releases', [201, '{"version":43}'])
      expect(watcher(full_env).rollback(41)).to eq(rolled_back_to: 41, release: 43)
      expect(JSON.parse(http.calls.last[:body])).to eq('release' => '41')
    end
  end

  describe '#watch' do
    it 'is healthy when health checks pass and no new issues appear for the window' do
      http.on('/up', [200, 'ok'])
      http.on('sentry.io', [200, '[]'])
      r = watcher(full_env).watch(since: '2027-01-01T11:59:00Z', minutes: 3)
      expect(r).to include(verdict: :healthy, blind_to: [])
      expect(r[:checks]).to eq(4)
    end

    it 'regresses on a loud new Sentry issue' do
      http.on('/up', [200, 'ok'])
      http.on('sentry.io', [200, '[{"shortId":"S2F-1","title":"NoMethodError","count":"9","userCount":2}]'])
      r = watcher(full_env).watch(since: '2027-01-01T11:59:00Z', minutes: 30)
      expect(r[:verdict]).to eq(:regressed)
      expect(r[:reasons].first).to include('S2F-1')
    end

    it 'regresses after three failed health checks in a row' do
      http.on('/up', [500, 'no'])
      r = watcher(full_env.except('SENTRY_AUTH_TOKEN')).watch(since: '2027-01-01T11:59:00Z', minutes: 30)
      expect(r).to include(verdict: :regressed, checks: 3, blind_to: [:errors])
    end

    it 'is blind, not healthy, with no way to observe production' do
      r = watcher({}).watch(since: '2027-01-01T11:59:00Z', minutes: 1)
      expect(r[:verdict]).to eq(:blind)
    end
  end

  describe '.cli' do
    it 'exits 3 and explains what is missing when credentials are absent' do
      out = StringIO.new
      code = described_class.cli(%w[deploy abc], out: out, watcher: watcher({}))
      expect(code).to eq(3)
      expect(out.string).to include('HEROKU_API_KEY')
    end
  end
end
