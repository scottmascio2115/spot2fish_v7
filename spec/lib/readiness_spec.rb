# frozen_string_literal: true

require 'rails_helper'

# Each dependency check, against the real thing where there is one in the test
# environment (the database, Solid Queue's tables, Active Storage's disk
# service, a real Redis for the tagged examples) and broken on purpose.
RSpec.describe Readiness do
  include QueueState

  before { described_class.reset! }
  after { described_class.reset! }

  def checks
    described_class.reset!
    described_class.report.checks
  end

  it 'reports one word for every dependency, in a fixed order' do
    expect(checks.keys).to eq(%i[database cache_redis cable_redis migrations queue_supervisor queue_backlog
                                 failed_jobs recurring_tasks storage])
    expect(checks.values).to all(be_in(%w[ok fail skipped]))
  end

  it 'is ready in the test environment, where Redis and Solid Queue are not in use' do
    report = described_class.report

    expect(report).to be_ready
    expect(report.checks).to include(database: 'ok', migrations: 'ok', cache_redis: 'skipped',
                                     cable_redis: 'skipped', queue_supervisor: 'skipped')
  end

  describe 'database' do
    it 'fails when the database does not answer, and skips what needs it' do
      allow(ActiveRecord::Base.connection_pool).to receive(:with_connection)
        .and_raise(ActiveRecord::ConnectionNotEstablished, 'could not connect to server at 10.1.2.3')

      report = described_class.report

      expect(report.failing).to eq(%w[database])
      expect(report.checks.slice(*described_class::NEEDS_DATABASE).values.uniq).to eq(%w[skipped])
    end

    it 'fails when a query hangs past the time limit' do
      stub_const('Readiness::CHECK_TIMEOUT', 0.05)
      # sleep-ok: stands in for a hung query; the 0.05 s limit under test cuts it short
      allow(ActiveRecord::Base.connection_pool).to receive(:with_connection) { sleep 1 }

      expect(checks[:database]).to eq('fail')
    end
  end

  describe 'migrations' do
    it 'fails when a migration is waiting to run' do
      context = ActiveRecord::Base.connection_pool.migration_context
      allow(ActiveRecord::Base.connection_pool).to receive(:migration_context).and_return(context)
      allow(context).to receive(:needs_migration?).and_return(true)

      expect(checks[:migrations]).to eq('fail')
    end

    it 'really compares db/migrate with the database' do
      version = ActiveRecord::Base.connection_pool.migration_context.migrations.last.version.to_s
      ActiveRecord::SchemaMigration.new(ActiveRecord::Base.connection_pool).delete_version(version)

      expect(checks[:migrations]).to eq('fail')
    end
  end

  describe 'the queue' do
    before { solid_queue_active }

    it 'fails queue_supervisor when no supervisor is registered, and only that' do
      report = described_class.report

      expect(report.failing).to eq(%w[queue_supervisor])
    end

    it 'is ok with a registered, beating supervisor and an empty queue' do
      register_queue_processes

      expect(checks).to include(queue_supervisor: 'ok', queue_backlog: 'ok', failed_jobs: 'ok',
                                recurring_tasks: 'ok')
    end

    it 'fails queue_supervisor when the heartbeats have stopped' do
      register_queue_processes(heartbeat: 10.minutes.ago)

      expect(checks[:queue_supervisor]).to eq('fail')
    end

    it 'fails queue_backlog when a job has waited too long' do
      register_queue_processes
      queue_job(:ready, at: 20.minutes.ago)

      expect(described_class.report.failing).to eq(%w[queue_backlog])
    end

    it 'tolerates a few failed jobs and fails failed_jobs past the threshold' do
      register_queue_processes
      QueueHealth::FAILED_MAX.times { queue_job(:failed) }
      expect(checks[:failed_jobs]).to eq('ok')

      queue_job(:failed)
      expect(checks[:failed_jobs]).to eq('fail')
    end

    it 'fails recurring_tasks when a task is long overdue' do
      register_queue_processes
      recurring_task('stopped', schedule: '*/10 * * * *')

      expect(described_class.report.failing).to eq(%w[recurring_tasks])
    end

    it 'fails every queue check when the queue tables cannot be read' do
      allow(QueueHealth).to receive(:snapshot).and_raise(ActiveRecord::StatementInvalid, 'relation does not exist')

      expect(described_class.report.failing).to eq(%w[queue_supervisor queue_backlog failed_jobs recurring_tasks])
    end
  end

  describe 'storage' do
    let(:service) { ActiveStorage::Blob.service }

    def stored_file(created_at:)
      ActiveStorage::Blob.create_and_upload!(io: StringIO.new('fish'), filename: 'fish.txt').tap do |blob|
        blob.update_columns(created_at: created_at)
      end
    end

    it 'is skipped while there is no settled stored file to look for' do
      stored_file(created_at: 5.minutes.ago)

      expect(checks[:storage]).to eq('skipped')
    end

    it 'is ok when a stored file is where the service looks for it' do
      stored_file(created_at: 2.hours.ago)

      expect(checks[:storage]).to eq('ok')
    end

    it 'fails when none of the newest stored files can be found' do
      2.times { service.delete(stored_file(created_at: 2.hours.ago).key) }

      expect(checks[:storage]).to eq('fail')
    end

    it 'fails when the service cannot be reached' do
      stored_file(created_at: 2.hours.ago)
      allow(service).to receive(:exist?).and_raise(SocketError, 'getaddrinfo: storage.example.net')

      expect(checks[:storage]).to eq('fail')
    end

    it 'never writes: it only asks whether files exist' do
      stored_file(created_at: 2.hours.ago)
      allow(service).to receive(:upload).and_call_original

      checks

      expect(service).not_to have_received(:upload)
    end

    it 'asks the service at most once a minute, however often the report is rebuilt' do
      stored_file(created_at: 2.hours.ago)
      allow(service).to receive(:exist?).and_call_original
      clock = 1_000.0
      allow(described_class).to receive(:monotonic) { clock }

      described_class.report
      clock += described_class::CACHE_FOR + 1
      described_class.report
      expect(service).to have_received(:exist?).once

      clock += described_class::STORAGE_CACHE_FOR
      described_class.report
      expect(service).to have_received(:exist?).twice
    end
  end

  describe 'caching' do
    it 'builds the report once per interval, whoever asks and however often' do
      clock = 500.0
      allow(described_class).to receive(:monotonic) { clock }
      allow(QueueHealth).to receive(:active?).and_call_original

      5.times { described_class.report }
      expect(QueueHealth).to have_received(:active?).once

      clock += described_class::CACHE_FOR - 1
      described_class.report
      expect(QueueHealth).to have_received(:active?).once

      clock += 2
      described_class.report
      expect(QueueHealth).to have_received(:active?).twice
    end

    it 'runs no query for a cached report' do
      described_class.report
      queries = []
      subscriber = ActiveSupport::Notifications.subscribe('sql.active_record') { |*, payload| queries << payload[:sql] }

      20.times { described_class.report }

      expect(queries).to be_empty
    ensure
      ActiveSupport::Notifications.unsubscribe(subscriber)
    end
  end

  it 'logs why a check failed, by error class only, and never returns it' do
    allow(Rails.logger).to receive(:warn)
    allow(ActiveRecord::Base.connection_pool).to receive(:with_connection)
      .and_raise(ActiveRecord::ConnectionNotEstablished, 'could not connect to server at 10.1.2.3')

    report = described_class.report

    expect(Rails.logger).to have_received(:warn).with('[readiness] database failed: ActiveRecord::ConnectionNotEstablished')
    expect(report.to_a.to_s).not_to include('10.1.2.3')
  end
end
