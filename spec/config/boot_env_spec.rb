# frozen_string_literal: true

require 'rails_helper'
require 'erb'
require 'yaml'
require 'tmpdir'
require 'fileutils'

# Environment variables read only while the app boots or a config file is
# rendered, so no spec running inside the already-booted suite sees them.
#
# * config/application.rb: SOLID_QUEUE_SHUTDOWN_TIMEOUT, read in a fresh
#   `bin/rails runner` (BootProbe, spec/support/boot_probe.rb).
# * config/queue.yml, config/cable.yml, config/database.yml: rendered here, in
#   this process, with ENV stubbed (never assigned: the suite runs in random
#   order), then parsed the way Rails parses them.
#
# Today's behaviour is pinned. A mistyped number falls back to its default
# with a one-line boot warning (EnvNumber, lib/env_number.rb; S2F-140); the
# gaps still open are marked "known gap".
RSpec.describe 'Boot-time environment variables' do
  def render_yaml(path)
    YAML.load(ERB.new(Rails.root.join(path).read).result, aliases: true)
  end

  # ENV.fetch(name, default) and ENV.fetch(name) { default } as if `name` were
  # unset, whatever the shell or CI job running the suite has set.
  def stub_unset(name)
    allow(ENV).to receive(:fetch).with(name, anything) { |_name, default| default }
    allow(ENV).to receive(:fetch).with(name) { |_name, &fallback| fallback.call }
    allow(ENV).to receive(:[]).with(name).and_return(nil)
  end

  def stub_set(name, value)
    allow(ENV).to receive(:fetch).with(name, anything).and_return(value)
    allow(ENV).to receive(:fetch).with(name).and_return(value)
    allow(ENV).to receive(:[]).with(name).and_return(value)
  end

  before do
    allow(ENV).to receive(:fetch).and_call_original
    allow(ENV).to receive(:[]).and_call_original
  end

  describe 'config/application.rb' do
    def shutdown_timeout(value)
      env = value.nil? ? {} : { 'SOLID_QUEUE_SHUTDOWN_TIMEOUT' => value }
      BootProbe.read(
        rails_env: 'test',
        script: '{ "config" => Rails.application.config.solid_queue.shutdown_timeout.to_i, ' \
                '"solid_queue" => SolidQueue.shutdown_timeout.to_i }',
        env:,
        unset: %w[SOLID_QUEUE_SHUTDOWN_TIMEOUT]
      )
    end

    it 'SOLID_QUEUE_SHUTDOWN_TIMEOUT: defaults, honours a number, and falls back to 15 seconds on a typo' do
      expect(shutdown_timeout(nil)).to eq('config' => 15, 'solid_queue' => 15)
      expect(shutdown_timeout('30')).to eq('config' => 30, 'solid_queue' => 30)
      # A typo used to become 0 seconds ("abc".to_i), leaving running jobs no
      # time to finish on SIGTERM. EnvNumber falls back to the default and
      # warns (spec/lib/env_number_spec.rb covers the warning).
      expect(shutdown_timeout('abc')).to eq('config' => 15, 'solid_queue' => 15)
    end
  end

  describe 'config/queue.yml' do
    def worker
      render_yaml('config/queue.yml').dig('production', 'workers', 0)
    end

    it 'queue.yml sizes the worker from JOB_THREADS and JOB_CONCURRENCY' do
      stub_unset('JOB_THREADS')
      stub_unset('JOB_CONCURRENCY')
      expect(worker).to include('threads' => 3, 'processes' => 1)

      stub_set('JOB_THREADS', '5')
      stub_set('JOB_CONCURRENCY', '2')
      expect(worker).to include('threads' => 5, 'processes' => 2)
    end

    it 'queue.yml falls back to the default on a mistyped JOB_THREADS or JOB_CONCURRENCY' do
      stub_set('JOB_THREADS', 'abc')
      stub_set('JOB_CONCURRENCY', 'abc')
      expect { expect(worker).to include('threads' => 3, 'processes' => 1) }
        .to output(/JOB_THREADS .*using 3\n.*JOB_CONCURRENCY .*using 1\n/m).to_stderr

      # Both have a minimum of 1: no threads or no processes is never meant.
      stub_set('JOB_THREADS', '0')
      stub_set('JOB_CONCURRENCY', '0')
      expect { expect(worker).to include('threads' => 3, 'processes' => 1) }.to output.to_stderr
    end

    # QA (S2F-140): the call sites, not just EnvNumber. Set-but-empty used to
    # render `threads:` with no value (nil); a padded number is still a number.
    it 'queue.yml treats a blank JOB_THREADS or JOB_CONCURRENCY as unset, quietly, and honours a padded number' do
      ['', '   '].each do |blank|
        stub_set('JOB_THREADS', blank)
        stub_set('JOB_CONCURRENCY', blank)
        expect { expect(worker).to include('threads' => 3, 'processes' => 1) }.not_to output.to_stderr
      end

      stub_set('JOB_THREADS', ' 4 ')
      stub_set('JOB_CONCURRENCY', "2\n")
      expect { expect(worker).to include('threads' => 4, 'processes' => 2) }.not_to output.to_stderr
    end

    it 'queue.yml warns with the variable names and defaults only, never the mistyped values' do
      stub_set('JOB_THREADS', 'tok-5150')
      stub_set('JOB_CONCURRENCY', '2.5x')

      expect { worker }.to output(
        "[boot] JOB_THREADS is not a valid whole number; using 3\n" \
        "[boot] JOB_CONCURRENCY is not a valid whole number; using 1\n"
      ).to_stderr
    end

    it 'gives every environment the same worker' do
      stub_set('JOB_THREADS', '5')
      stub_set('JOB_CONCURRENCY', '2')
      queue = render_yaml('config/queue.yml')

      expect(%w[development test production].map { |env| queue.dig(env, 'workers', 0) }.uniq)
        .to eq([{ 'queues' => '*', 'threads' => 5, 'processes' => 2, 'polling_interval' => 1 }])
    end
  end

  describe 'config/cable.yml' do
    def cable_test_entry
      render_yaml('config/cable.yml')['test']
    end

    it 'cable.yml switches the test adapter on E2E_REAL_BACKENDS' do
      stub_unset('REDIS_URL')

      stub_unset('E2E_REAL_BACKENDS')
      expect(cable_test_entry).to eq('adapter' => 'test')

      stub_set('E2E_REAL_BACKENDS', '1')
      expect(cable_test_entry).to eq('adapter' => 'redis', 'url' => 'redis://localhost:6379/1',
                                     'channel_prefix' => 'spot2fish_clone_e2e')

      stub_set('REDIS_URL', 'redis://cache.example.test:6380/2')
      expect(cable_test_entry).to include('adapter' => 'redis', 'url' => 'redis://cache.example.test:6380/2')
    end

    it 'cable.yml takes only "1" as on for E2E_REAL_BACKENDS' do
      %w[true yes on 0].push('').each do |value|
        stub_set('E2E_REAL_BACKENDS', value)

        expect(cable_test_entry).to eq('adapter' => 'test'), "E2E_REAL_BACKENDS=#{value.inspect} switched to Redis"
      end
    end
  end

  describe 'config/database.yml' do
    let(:root) { Pathname.new('/tmp/worktrees/Card-42.Review') }
    let!(:source) { Rails.root.join('config/database.yml').read }

    before do
      allow(Rails).to receive(:root).and_return(root)
      allow(File).to receive(:file?).and_call_original
    end

    # Rendered as if the app lived in `root`, a folder that does not exist.
    def test_database(git_is_file:)
      allow(File).to receive(:file?).with(File.join(root.to_s, '.git')).and_return(git_is_file)

      YAML.load(ERB.new(source).result, aliases: true).dig('test', 'database')
    end

    it 'TEST_DATABASE_NAME overrides the per-worktree test database name' do
      stub_set('TEST_DATABASE_NAME', 'spot2fish_test_override')
      expect(test_database(git_is_file: true)).to eq('spot2fish_test_override')
      expect(test_database(git_is_file: false)).to eq('spot2fish_test_override')

      stub_unset('TEST_DATABASE_NAME')
      # A linked worktree (.git is a file): named after its folder, lower-cased,
      # every run of other characters turned into one underscore.
      expect(test_database(git_is_file: true)).to eq('spot2fish_test_card_42_review')
      # The main checkout (.git is a directory).
      expect(test_database(git_is_file: false)).to eq('spot2fish_clone_test')
    end

    it 'an empty TEST_DATABASE_NAME still counts as set and leaves the test database unnamed ' \
       '(known gap, see I-090 notes)' do
      stub_set('TEST_DATABASE_NAME', '')

      expect(test_database(git_is_file: true)).to be_nil
    end

    it 'database.yml counts the same JOB_THREADS the queue uses, typo or not' do
      stub_unset('DB_POOL')
      stub_unset('RAILS_MAX_THREADS')
      pool = -> { YAML.load(ERB.new(source).result, aliases: true).dig('production', 'pool') }

      stub_set('JOB_THREADS', '7')
      expect(pool.call).to eq(3 + 7 + 5)

      # "abc".to_i used to count 0 here while the queue got the string.
      stub_set('JOB_THREADS', 'abc')
      expect { expect(pool.call).to eq(3 + 3 + 5) }.to output(/JOB_THREADS .*using 3/).to_stderr
    end

    # QA (S2F-140): blank used to count as 0 ("".to_i), shrinking the pool to 8.
    it 'database.yml counts a blank JOB_THREADS as the default, quietly, and a padded one as its number' do
      stub_unset('DB_POOL')
      stub_unset('RAILS_MAX_THREADS')
      pool = -> { YAML.load(ERB.new(source).result, aliases: true).dig('production', 'pool') }

      ['', '  '].each do |blank|
        stub_set('JOB_THREADS', blank)
        expect { expect(pool.call).to eq(3 + 3 + 5) }.not_to output.to_stderr
      end

      stub_set('JOB_THREADS', ' 6 ')
      expect { expect(pool.call).to eq(3 + 6 + 5) }.not_to output.to_stderr

      stub_set('JOB_THREADS', '0')
      expect { expect(pool.call).to eq(3 + 3 + 5) }
        .to output("[boot] JOB_THREADS is not a valid whole number; using 3\n").to_stderr
    end

    it 'database.yml leaves an explicit DB_POOL alone and never parses JOB_THREADS for it' do
      stub_set('DB_POOL', '20')
      stub_set('JOB_THREADS', 'abc')

      expect { expect(YAML.load(ERB.new(source).result, aliases: true).dig('production', 'pool')).to eq(20) }
        .not_to output.to_stderr
    end

    # The examples above stub File.file?; these use a real folder, so a check
    # that cannot tell a .git file from a .git directory fails here.
    context 'with a real checkout on disk' do
      let(:tmp) { Pathname.new(Dir.mktmpdir) }
      let(:root) { tmp.join('QA Tree.124').tap(&:mkpath) }

      after { FileUtils.rm_rf(tmp) }

      def rendered_test_database
        YAML.load(ERB.new(source).result, aliases: true).dig('test', 'database')
      end

      it 'names a linked worktree (.git is a file) after its folder' do
        stub_unset('TEST_DATABASE_NAME')
        root.join('.git').write("gitdir: /elsewhere/.git/worktrees/qa\n")

        expect(rendered_test_database).to eq('spot2fish_test_qa_tree_124')
      end

      it 'keeps the shared name in the main checkout (.git is a directory)' do
        stub_unset('TEST_DATABASE_NAME')
        root.join('.git').mkpath

        expect(rendered_test_database).to eq('spot2fish_clone_test')
      end
    end
  end
end
