# frozen_string_literal: true

require 'rails_helper'
require 'open3'
require 'json'

# config/puma.rb decides whether anything runs the job queue in production. It
# is only ever evaluated by Puma at boot, so no other spec loads it: a slip
# there would leave jobs stored and never executed. Each example evaluates the
# real file in a fresh Ruby process with the given environment and reads back
# what Puma was told. (The queue-in-puma workflow then proves the supervisor
# really starts and runs jobs.)
RSpec.describe 'config/puma.rb' do
  probe = <<~RUBY
    require "puma"
    require "puma/configuration"
    require "json"
    config = Puma::Configuration.new(config_files: ["config/puma.rb"])
    config.clamp
    plugins = config.plugins.instance_variable_get(:@instances)
    puts JSON.generate(
      solid_queue: plugins.any? { |plugin| plugin.respond_to?(:start_async, true) },
      mode: config.options[:solid_queue_mode],
      preload_app: config.options[:preload_app],
      workers: config.options[:workers],
      max_threads: config.options[:max_threads],
      binds: config.options[:binds],
      pidfile: config.options[:pidfile]
    )
  RUBY

  define_method(:puma_options) do |env|
    cleared = %w[RAILS_ENV RACK_ENV SOLID_QUEUE_IN_PUMA SOLID_QUEUE_SUPERVISOR_MODE WEB_CONCURRENCY RAILS_MAX_THREADS
                 PORT PIDFILE].index_with { nil }
    output, status = Open3.capture2e(cleared.merge(env), RbConfig.ruby, '-e', probe, chdir: Rails.root.to_s)
    raise "puma.rb did not load: #{output}" unless status.success?

    JSON.parse(output.lines.last, symbolize_names: true)
  end

  it 'runs the Solid Queue supervisor inside Puma in production with nothing set' do
    expect(puma_options('RAILS_ENV' => 'production'))
      .to include(solid_queue: true, mode: 'async', workers: 0, max_threads: 3)
  end

  it 'still runs exactly one supervisor, in the preloaded master, when Puma has workers' do
    %w[2 3].each do |workers|
      expect(puma_options('RAILS_ENV' => 'production', 'WEB_CONCURRENCY' => workers))
        .to include(solid_queue: true, mode: 'async', preload_app: true, workers: workers.to_i)
    end
  end

  # Heroku's Node.js buildpack exports WEB_CONCURRENCY=1 on a 512 MB dyno. Left
  # to Puma that is cluster mode with a single worker: a second copy of the app
  # in memory for nothing, and a warning at every boot.
  it 'runs in single mode, supervisor included, when WEB_CONCURRENCY is 1' do
    ['1', ' 1 '].each do |value|
      expect(puma_options('RAILS_ENV' => 'production', 'WEB_CONCURRENCY' => value))
        .to include(solid_queue: true, mode: 'async', workers: 0, max_threads: 3)
    end
  end

  it 'can be turned off with SOLID_QUEUE_IN_PUMA' do
    %w[0 false off no FALSE].each do |value|
      expect(puma_options('RAILS_ENV' => 'production', 'SOLID_QUEUE_IN_PUMA' => value))
        .to include(solid_queue: false), "SOLID_QUEUE_IN_PUMA=#{value} left the supervisor on"
    end
  end

  it 'can use forked processes instead of threads' do
    expect(puma_options('RAILS_ENV' => 'production', 'SOLID_QUEUE_SUPERVISOR_MODE' => 'fork'))
      .to include(solid_queue: true, mode: 'fork')
  end

  it 'stays out of the way in development and test unless asked for' do
    expect(puma_options('RAILS_ENV' => 'development')).to include(solid_queue: false)
    expect(puma_options('RAILS_ENV' => 'test')).to include(solid_queue: false)
    expect(puma_options({})).to include(solid_queue: false)
    expect(puma_options('RAILS_ENV' => 'development', 'SOLID_QUEUE_IN_PUMA' => '1')).to include(solid_queue: true)
  end

  it 'binds to PORT (default 3000) and writes PIDFILE only when set' do
    expect(puma_options('RAILS_ENV' => 'production')).to include(binds: ['tcp://0.0.0.0:3000'], pidfile: nil)
    expect(puma_options('RAILS_ENV' => 'production', 'PORT' => '4567')).to include(binds: ['tcp://0.0.0.0:4567'])
    expect(puma_options('RAILS_ENV' => 'production', 'PIDFILE' => 'tmp/pids/probe.pid'))
      .to include(binds: ['tcp://0.0.0.0:3000'], pidfile: 'tmp/pids/probe.pid')
  end

  it 'refuses to load with a PORT that is not a number, rather than binding somewhere else' do
    expect { puma_options('RAILS_ENV' => 'production', 'PORT' => 'abc') }
      .to raise_error(RuntimeError, /puma\.rb did not load.*invalid value for Integer\(\): "abc"/m)
  end

  # config/database.yml: the pool has to cover Puma's threads plus the queue's.
  describe 'the database pool' do
    def pool(env)
      cleared = %w[DB_POOL RAILS_MAX_THREADS JOB_THREADS].index_with { nil }
      # The app renders database.yml after config/application.rb has loaded
      # EnvNumber (lib/env_number.rb), which the pool line calls; so does this.
      script = 'require "erb"; require "yaml"; require "./lib/env_number"; ' \
               'puts YAML.load(ERB.new(File.read("config/database.yml")).result, aliases: true)["production"]["pool"]'
      output, = Open3.capture2e(cleared.merge(env), RbConfig.ruby, '-e', script, chdir: Rails.root.to_s)
      Integer(output.strip)
    end

    it 'covers request threads, job threads and the queue\'s own connections' do
      expect(pool({})).to eq(3 + 3 + 5)
      expect(pool('RAILS_MAX_THREADS' => '5', 'JOB_THREADS' => '4')).to eq(5 + 4 + 5)
      expect(pool('DB_POOL' => '7')).to eq(7)
    end

    it 'matches the job thread count the queue is configured with' do
      queue = YAML.load(ERB.new(Rails.root.join('config/queue.yml').read).result, aliases: true)

      expect(queue.dig('production', 'workers', 0, 'threads')).to eq(3)
    end
  end
end
