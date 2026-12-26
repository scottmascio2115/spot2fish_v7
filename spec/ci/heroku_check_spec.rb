# frozen_string_literal: true

require 'spec_helper'
require 'json'
require 'stringio'
require_relative '../../script/heroku_check'

RSpec.describe HerokuCheck do
  let(:expected) { YAML.safe_load_file(File.expand_path('../../config/heroku.yml', __dir__)) }
  let(:config_vars) do
    { 'DATABASE_URL' => 'postgres://secret', 'REDIS_URL' => 'rediss://secret', 'RAILS_MASTER_KEY' => 'topsecret',
      'SENTRY_DSN' => 'https://secret', 'RAILS_ENV' => 'production' }
  end
  let(:web) do
    { 'type' => 'web', 'quantity' => 1, 'size' => 'Basic', 'command' => 'bundle exec puma -C config/puma.rb' }
  end
  let(:plan) { 'heroku-postgresql:essential-0' }
  let(:app) { { 'acm' => true, 'maintenance' => false, 'build_stack' => { 'name' => 'heroku-24' } } }
  let(:calls) { [] }
  let(:http) do
    lambda do |method, url, **|
      calls << method
      [200, JSON.generate(answers.fetch(url[%r{/apps/[^/]+/?(.*)\z}, 1]))]
    end
  end
  let(:answers) do
    { '' => app, 'config-vars' => config_vars, 'addons' => [{ 'plan' => { 'name' => plan } }],
      'formation' => [{ 'type' => 'release', 'quantity' => 0 }, web] }
  end

  def check(dynos: nil)
    described_class.new(env: { 'HEROKU_API_KEY' => 'k' }, http: http, expected: expected, dynos: dynos)
  end

  it 'passes for production as it should be' do
    expect(check.problems).to eq([])
  end

  it 'only ever reads' do
    check.problems
    expect(calls.uniq).to eq([:get])
  end

  {
    'no web dyno running' => [-> { web['quantity'] = 0 }, /0 web dynos/],
    'a web command that is not the Procfile one' => [-> { web['command'] = 'rails server' }, /web runs `rails server`/],
    'a dyno size nobody listed' => [-> { web['size'] = 'Huge' }, /dyno size Huge is not in/],
    'another stack' => [-> { app['build_stack'] = { 'name' => 'heroku-22' } }, /stack is heroku-22/],
    'certificates that nobody renews' => [-> { app['acm'] = false }, /certificate/],
    'maintenance mode left on' => [-> { app['maintenance'] = true }, /maintenance/],
    'a missing config var' => [-> { config_vars.delete('SENTRY_DSN') }, /SENTRY_DSN is not set/],
    'a blank config var' => [-> { config_vars['REDIS_URL'] = ' ' }, /REDIS_URL is not set/],
    'the wrong Rails environment' => [-> { config_vars['RAILS_ENV'] = 'staging' }, /RAILS_ENV is not production/],
    'no database add-on' => [-> { answers['addons'] = [] }, /no database plan/],
    'more threads than the database has connections for' =>
      [-> { config_vars['RAILS_MAX_THREADS'] = '12' }, /1 dyno x 20 connections, plus 3 spare, is 23.*allows 20/]
  }.each do |name, (break_it, message)|
    it "fails on #{name}" do
      instance_exec(&break_it)
      expect(check.problems).to contain_exactly(message)
    end
  end

  describe 'asking about more dynos than run today' do
    it 'names everything that has to change first' do
      expect(check(dynos: 2).problems)
        .to contain_exactly(/Basic allows 1 dyno, not 2/, /2 dynos x 11 connections, plus 3 spare, is 25.*allows 20/)
    end

    it 'passes once the size and the database allow it' do
      web['size'] = 'Standard-1X'
      answers['addons'] = [{ 'plan' => { 'name' => 'heroku-postgresql:essential-2' } }]
      expect(check(dynos: 2).problems).to eq([])
    end

    it 'counts a pool set by hand' do
      web['size'] = 'Standard-1X'
      config_vars['DB_POOL'] = '8'
      expect(check(dynos: 2).problems).to eq([])
    end
  end

  describe 'the command' do
    def cli(*args, env: { 'HEROKU_API_KEY' => 'k' })
      out = StringIO.new
      [described_class.cli(args, env: env, http: http, out: out), out.string]
    end

    it 'exits 0 and never prints a config value' do
      code, text = cli
      expect(code).to eq(0)
      expect(text).to include('ok')
      expect(text).not_to include('secret')
    end

    it 'exits 1 and lists the problems' do
      code, text = cli('--dynos', '2')
      expect(code).to eq(1)
      expect(text).to include('Basic allows 1 dyno')
    end

    it 'exits 3 without a key' do
      expect(cli(env: {}).first).to eq(3)
    end

    it 'exits 64 on an argument it does not know' do
      expect(cli('--dynos', 'two').first).to eq(64)
    end
  end

  it 'reports what Heroku answered when a read fails' do
    failing = ->(*, **) { [403, 'nope'] }
    checker = described_class.new(env: { 'HEROKU_API_KEY' => 'k' }, http: failing, expected: expected)
    expect { checker.problems }.to raise_error(described_class::Error, /403/)
  end
end
