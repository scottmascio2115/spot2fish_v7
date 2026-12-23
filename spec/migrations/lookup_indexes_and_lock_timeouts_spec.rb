# frozen_string_literal: true

require 'rails_helper'

Rails.root.glob('db/migrate/2026121023000*.rb').each { |file| require file }
require Rails.root.join('db/migrate/20261211043500_add_trophy_revoked_at_to_catches.rb')
require Rails.root.join('db/migrate/20261211120000_add_creator_to_trips.rb')

# Two ways a migration that looks fine can hurt an unattended release:
#
#   * A concurrent index build that is interrupted leaves an INVALID index
#     behind. `add_index ..., if_not_exists: true` accepts it on the next run
#     and records the migration as done; Postgres never reads an invalid
#     index, so the lookup stays a full scan and nothing says so.
#   * `ALTER TABLE` needs a brief exclusive lock. With no lock timeout it
#     queues behind any long-running query on the table, and every other
#     query on that table queues behind it.
#
# Isolation as in join_table_constraints_spec.rb: the migrations run outside a
# transaction, in a throwaway Postgres schema the connection's search_path
# points at. The suite's own tables are never touched.
module LookupIndexMigrationSpec
  SCRATCH = 'lookup_index_migration_spec'

  # Just enough of each table, as it was before these migrations, with rows.
  PRE_MIGRATION_DDL = <<~SQL.squish
    CREATE TABLE users (id bigserial PRIMARY KEY, created_at timestamp(6) NOT NULL DEFAULT now());
    CREATE TABLE spots (id bigserial PRIMARY KEY, state character varying, city character varying,
                        created_at timestamp(6) NOT NULL DEFAULT now());
    CREATE TABLE trips (id bigserial PRIMARY KEY);
    CREATE TABLE catches (id bigserial PRIMARY KEY);
    CREATE TABLE email_prospects (id bigserial PRIMARY KEY, email character varying);
    CREATE TABLE trip_emails (id bigserial PRIMARY KEY, email character varying);
    INSERT INTO users DEFAULT VALUES;
    INSERT INTO spots (state, city) VALUES ('Florida', 'Tampa');
    INSERT INTO trips DEFAULT VALUES;
    INSERT INTO catches DEFAULT VALUES;
    INSERT INTO email_prospects (email) VALUES ('a@example.test');
    INSERT INTO trip_emails (email) VALUES ('b@example.test');
  SQL

  # migration => [table, index name, the definition db/schema.rb gives it]
  LOOKUPS = {
    IndexEmailProspectsOnEmail => ['email_prospects', 'index_email_prospects_on_email', '(email)'],
    IndexTripEmailsOnEmail => ['trip_emails', 'index_trip_emails_on_email', '(email)'],
    IndexSpotsOnStateAndCity => ['spots', 'index_spots_on_state_and_city', '(state, city)'],
    IndexUsersOnCreatedAt => ['users', 'index_users_on_created_at', '(created_at)'],
    IndexSpotsOnCreatedAt => ['spots', 'index_spots_on_created_at', '(created_at)']
  }.freeze
end

RSpec.describe 'lookup-index and lock-timeout migrations', :without_transaction do
  self.use_transactional_tests = false

  let(:scratch) { LookupIndexMigrationSpec::SCRATCH }
  let(:lookups) { LookupIndexMigrationSpec::LOOKUPS }
  let(:connection) { ActiveRecord::Base.lease_connection }

  after(:all) do
    connection = ActiveRecord::Base.lease_connection
    scratch = LookupIndexMigrationSpec::SCRATCH
    leftovers = [
      connection.select_value("SELECT nspname FROM pg_namespace WHERE nspname = '#{scratch}'"),
      connection.select_value('SHOW search_path')[scratch],
      connection.select_value('SHOW lock_timeout').then { |value| value unless value == '0' }
    ].compact
    raise "lookup-index migration spec did not restore the database: #{leftovers.inspect}" if leftovers.any?
  end

  around do |example|
    original_path = connection.schema_search_path
    connection.execute("DROP SCHEMA IF EXISTS #{scratch} CASCADE")
    connection.execute("CREATE SCHEMA #{scratch}")
    connection.schema_search_path = scratch
    connection.execute(LookupIndexMigrationSpec::PRE_MIGRATION_DDL)
    # A migration that waits for a lock for ever would hang the suite: fail instead.
    connection.execute("SET statement_timeout = '15s'")
    example.run
  ensure
    connection.execute('RESET statement_timeout')
    connection.schema_search_path = original_path
    connection.execute("DROP SCHEMA IF EXISTS #{scratch} CASCADE")
    connection.schema_cache.clear!
  end

  # Runs a real migration class and returns what it logged.
  def migrate(migration, direction = :up)
    captured = StringIO.new
    original = $stdout
    $stdout = captured
    begin
      migration.new.migrate(direction)
    ensure
      $stdout = original
    end
    captured.string
  end

  # [valid?, definition] of an index in the scratch schema, or nil.
  def index(name)
    connection.select_rows(<<~SQL.squish).first
      SELECT i.indisvalid AND i.indisready, pg_get_indexdef(i.indexrelid)
      FROM pg_index i JOIN pg_class c ON c.oid = i.indexrelid JOIN pg_namespace n ON n.oid = c.relnamespace
      WHERE n.nspname = '#{scratch}' AND c.relname = '#{name}'
    SQL
  end

  def columns(table)
    connection.select_values(
      "SELECT column_name FROM information_schema.columns WHERE table_schema = '#{scratch}' AND table_name = '#{table}'"
    )
  end

  # What an interrupted `CREATE INDEX CONCURRENTLY` leaves: an index of that
  # name that exists and is INVALID. The build is made to fail on the first
  # row (division by zero), which is as far as an interruption can get.
  def plant_invalid_index(table, name)
    expect { connection.execute("CREATE INDEX CONCURRENTLY #{name} ON #{table} ((1 / (id - id)))") }
      .to raise_error(ActiveRecord::StatementInvalid, /division by zero/)
    expect(index(name)&.first).to be(false)
  end

  describe 'the five lookup indexes' do
    it 'builds each one valid, with the definition db/schema.rb has' do
      lookups.each do |migration, (table, name, definition)|
        migrate(migration)

        expect(index(name)).to eq([true, "CREATE INDEX #{name} ON #{scratch}.#{table} USING btree #{definition}"])
      end
    end

    it 'drops and rebuilds an INVALID index left by an interrupted build' do
      lookups.each do |migration, (table, name, definition)|
        plant_invalid_index(table, name)

        log = migrate(migration)

        expect(log).to include("#{table}: dropping INVALID index #{name} left by a failed build")
        expect(index(name)).to eq([true, "CREATE INDEX #{name} ON #{scratch}.#{table} USING btree #{definition}"])
      end
    end

    it 'leaves a valid index alone on a second run' do
      lookups.each do |migration, (_table, name, _definition)|
        migrate(migration)
        oid = connection.select_value("SELECT '#{scratch}.#{name}'::regclass::oid")

        expect(migrate(migration)).not_to include('dropping INVALID')
        expect(connection.select_value("SELECT '#{scratch}.#{name}'::regclass::oid")).to eq(oid)
      end
    end

    it 'rolls back, and rolls back again, without error' do
      lookups.each do |migration, (_table, name, _definition)|
        migrate(migration)

        2.times { migrate(migration, :down) }

        expect(index(name)).to be_nil
      end
    end
  end

  # S2F-074 drops trip_emails. The upgrade path replays every non-transactional
  # migration after all of them ran, so this one meets a table that is gone.
  describe 'a lookup index whose table a later migration dropped' do
    it 'IndexTripEmailsOnEmail is a no-op once trip_emails is gone' do
      connection.execute('DROP TABLE trip_emails')
      connection.schema_cache.clear!

      log = nil
      expect { log = migrate(IndexTripEmailsOnEmail) }.not_to raise_error

      expect(log).to include('trip_emails: table is gone (dropped by a later migration), no index to build')
      expect(index('index_trip_emails_on_email')).to be_nil
    end
  end

  describe 'AddCreatorToTrips' do
    it 'rebuilds an INVALID creator index and finishes the foreign key' do
      connection.execute('ALTER TABLE trips ADD creator_id bigint')
      plant_invalid_index('trips', 'index_trips_on_creator_id')

      log = migrate(AddCreatorToTrips)

      expect(log).to include('trips: dropping INVALID index index_trips_on_creator_id')
      expect(index('index_trips_on_creator_id'))
        .to eq([true, "CREATE INDEX index_trips_on_creator_id ON #{scratch}.trips USING btree (creator_id)"])
      expect(connection.select_value(<<~SQL.squish)).to be(true)
        SELECT convalidated FROM pg_constraint
        WHERE conrelid = '#{scratch}.trips'::regclass AND contype = 'f'
      SQL
    end

    it 'runs twice and rolls back twice' do
      2.times { migrate(AddCreatorToTrips) }
      expect(columns('trips')).to include('creator_id')

      2.times { migrate(AddCreatorToTrips, :down) }
      expect(columns('trips')).to eq(['id'])
    end
  end

  # A long-running query on the table, held open on a second connection.
  describe 'when another session holds a conflicting lock' do
    let(:other) { ActiveRecord::Base.connection_pool.checkout }

    before do
      stub_const('DbIntegrity::SafeConstraints::LOCK_TIMEOUT', '200ms')
      stub_const('DbIntegrity::SafeConstraints::LOCK_ATTEMPTS', 3)
      stub_const('DbIntegrity::SafeConstraints::LOCK_RETRY_SLEEP', 0)
      # Read before it changes: `connection` is still on the scratch schema when
      # `after` runs, and this connection goes back to the pool for other specs.
      @other_path = other.schema_search_path
      other.schema_search_path = scratch
    end

    after do
      other.rollback_db_transaction # a no-op (with a notice) when the example already released the lock
      other.schema_search_path = @other_path
      ActiveRecord::Base.connection_pool.checkin(other)
    end

    def hold_lock(table, mode)
      other.begin_db_transaction
      other.execute("LOCK TABLE #{table} IN #{mode} MODE")
    end

    def release_lock
      other.rollback_db_transaction
    end

    def alter_statements(&)
      seen = []
      wanted = /\A(ALTER TABLE|SET lock_timeout|RESET)/
      callback = ->(*, payload) { seen << payload[:sql] if payload[:sql].match?(wanted) }
      ActiveSupport::Notifications.subscribed(callback, 'sql.active_record', &)
      seen
    end

    it 'AddTrophyRevokedAtToCatches gives up after its attempts instead of queueing, then runs once the lock is gone' do
      hold_lock('catches', 'ACCESS SHARE') # what any SELECT on catches holds
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      statements = alter_statements do
        expect { migrate(AddTrophyRevokedAtToCatches) }.to raise_error(StandardError, /lock timeout/i)
      end

      expect(Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).to be < 5
      expect(statements.grep(/ALTER TABLE/).size).to eq(3)
      expect(statements.first).to eq("SET lock_timeout = '200ms'")
      expect(columns('catches')).to eq(['id'])
      expect(connection.select_value('SHOW lock_timeout')).to eq('0')

      release_lock
      migrate(AddTrophyRevokedAtToCatches)

      expect(columns('catches')).to include('trophy_revoked_at')
    end

    it 'AddTrophyRevokedAtToCatches succeeds on a retry when the lock is released in between' do
      hold_lock('catches', 'ACCESS SHARE')
      allow_any_instance_of(AddTrophyRevokedAtToCatches).to receive(:sleep) { release_lock }

      statements = alter_statements { migrate(AddTrophyRevokedAtToCatches) }

      expect(statements.grep(/ALTER TABLE/).size).to eq(2)
      expect(columns('catches')).to include('trophy_revoked_at')
    end

    it 'AddCreatorToTrips gives up on the column behind a long-running query on trips' do
      hold_lock('trips', 'ACCESS SHARE')

      expect { migrate(AddCreatorToTrips) }.to raise_error(StandardError, /lock timeout/i)

      expect(columns('trips')).to eq(['id'])
    end

    it 'AddCreatorToTrips gives up on the foreign key behind a write on users, and a re-run finishes the job' do
      hold_lock('users', 'ROW EXCLUSIVE') # what any INSERT or UPDATE on users holds

      expect { migrate(AddCreatorToTrips) }.to raise_error(StandardError, /lock timeout/i)

      # The column and index were committed (no DDL transaction); the key was not added.
      expect(columns('trips')).to include('creator_id')
      expect(index('index_trips_on_creator_id')&.first).to be(true)
      expect(connection.foreign_key_exists?(:trips, :users, column: :creator_id)).to be(false)

      release_lock
      migrate(AddCreatorToTrips)

      expect(connection.foreign_key_exists?(:trips, :users, column: :creator_id)).to be(true)
    end

    it 'rolling AddTrophyRevokedAtToCatches back gives up behind a long-running query too' do
      migrate(AddTrophyRevokedAtToCatches)
      hold_lock('catches', 'ACCESS SHARE')

      expect { migrate(AddTrophyRevokedAtToCatches, :down) }.to raise_error(StandardError, /lock timeout/i)

      expect(columns('catches')).to include('trophy_revoked_at')
    end
  end
end
