# frozen_string_literal: true

require 'rails_helper'

Rails.root.glob('db/migrate/*_drop_trip_emails.rb').each { |file| require file }

# Isolation as in lookup_indexes_and_lock_timeouts_spec.rb: the migration runs
# outside a transaction, in a throwaway Postgres schema the connection's
# search_path points at. The suite's own tables are never touched.
module DropTripEmailsSpec
  SCRATCH = 'drop_trip_emails_spec'

  # trips (just enough of it) and trip_emails as db/schema.rb had it, with rows.
  PRE_MIGRATION_DDL = <<~SQL.squish
    CREATE TABLE trips (id bigserial PRIMARY KEY, name character varying);
    CREATE TABLE trip_emails (id bigserial PRIMARY KEY, email character varying NOT NULL,
                              created_at timestamp(6) NOT NULL, updated_at timestamp(6) NOT NULL, trip_id bigint);
    CREATE INDEX index_trip_emails_on_email ON trip_emails (email);
    CREATE INDEX index_trip_emails_on_trip_id ON trip_emails (trip_id);
    ALTER TABLE trip_emails ADD CONSTRAINT fk_trip_emails_trips FOREIGN KEY (trip_id) REFERENCES trips (id);
    INSERT INTO trips (name) VALUES ('Keys'), ('Glades');
    INSERT INTO trip_emails (email, trip_id, created_at, updated_at)
      VALUES ('a@example.test', 1, now(), now()), ('b@example.test', NULL, now(), now());
  SQL
end

RSpec.describe 'DropTripEmails', :without_transaction do
  self.use_transactional_tests = false

  let(:scratch) { DropTripEmailsSpec::SCRATCH }
  let(:connection) { ActiveRecord::Base.lease_connection }

  after(:all) do
    connection = ActiveRecord::Base.lease_connection
    scratch = DropTripEmailsSpec::SCRATCH
    leftovers = [
      connection.select_value("SELECT nspname FROM pg_namespace WHERE nspname = '#{scratch}'"),
      connection.select_value('SHOW search_path')[scratch],
      connection.select_value('SHOW lock_timeout').then { |value| value unless value == '0' }
    ].compact
    raise "drop-trip-emails migration spec did not restore the database: #{leftovers.inspect}" if leftovers.any?
  end

  around do |example|
    original_path = connection.schema_search_path
    connection.execute("DROP SCHEMA IF EXISTS #{scratch} CASCADE")
    connection.execute("CREATE SCHEMA #{scratch}")
    connection.schema_search_path = scratch
    connection.execute(DropTripEmailsSpec::PRE_MIGRATION_DDL)
    connection.schema_cache.clear!
    # A migration that waits for a lock for ever would hang the suite: fail instead.
    connection.execute("SET statement_timeout = '15s'")
    example.run
  ensure
    connection.execute('RESET statement_timeout')
    connection.schema_search_path = original_path
    connection.execute("DROP SCHEMA IF EXISTS #{scratch} CASCADE")
    connection.schema_cache.clear!
  end

  # Runs the real migration and returns what it logged.
  def migrate(direction = :up)
    captured = StringIO.new
    original = $stdout
    $stdout = captured
    begin
      DropTripEmails.new.migrate(direction)
    ensure
      $stdout = original
    end
    captured.string
  end

  # Everything named after trip_emails that is left in the scratch schema:
  # the table, its sequence, its primary key and its indexes.
  def leftover_relations
    connection.select_values(<<~SQL.squish)
      SELECT c.relname FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
      WHERE n.nspname = '#{scratch}' AND c.relname LIKE '%trip_emails%'
    SQL
  end

  def foreign_keys_to_trips
    connection.select_value("SELECT COUNT(*) FROM pg_constraint WHERE confrelid = '#{scratch}.trips'::regclass")
  end

  def trips
    connection.select_rows('SELECT id, name FROM trips ORDER BY id')
  end

  def statements(&)
    seen = []
    callback = ->(*, payload) { seen << payload[:sql] }
    ActiveSupport::Notifications.subscribed(callback, 'sql.active_record', &)
    seen
  end

  it 'drops trip_emails with its rows, indexes and foreign key' do
    log = migrate

    expect(leftover_relations).to be_empty
    expect(foreign_keys_to_trips).to eq(0)
    expect(trips).to eq([[1, 'Keys'], [2, 'Glades']])
    expect(log).not_to include('@')
  end

  it 'is a no-op when run again' do
    migrate

    expect { migrate }.not_to raise_error
    expect(leftover_relations).to be_empty
    expect(trips.size).to eq(2)
  end

  it 'down recreates the table empty, as it was' do
    migrate
    2.times { migrate(:down) } # the second is a no-op, as a retried rollback needs

    columns = connection.columns('trip_emails').map { |c| [c.name, c.sql_type, c.null] }
    expect(columns).to contain_exactly(
      ['id', 'bigint', false], ['email', 'character varying', false], ['trip_id', 'bigint', true],
      ['created_at', 'timestamp(6) without time zone', false], ['updated_at', 'timestamp(6) without time zone', false]
    )
    indexes = connection.indexes('trip_emails').map { |i| [i.name, i.columns, i.unique] }
    expect(indexes).to contain_exactly(['index_trip_emails_on_email', ['email'], false],
                                       ['index_trip_emails_on_trip_id', ['trip_id'], false])
    keys = connection.foreign_keys('trip_emails').map { |k| [k.to_table.delete_prefix("#{scratch}."), k.column] }
    expect(keys).to eq([%w[trips trip_id]])
    expect(connection.select_value('SELECT COUNT(*) FROM trip_emails')).to eq(0)
    expect(trips.size).to eq(2)

    migrate
    expect(leftover_relations).to be_empty
  end

  # Dropping the table also locks trips (its foreign key). What any SELECT on
  # trips holds, kept open on a second connection, must not make it queue.
  describe 'when another session is reading trips' do
    let(:other) { ActiveRecord::Base.connection_pool.checkout }

    before do
      stub_const('DbIntegrity::SafeConstraints::LOCK_TIMEOUT', '200ms')
      stub_const('DbIntegrity::SafeConstraints::LOCK_ATTEMPTS', 3)
      stub_const('DbIntegrity::SafeConstraints::LOCK_RETRY_SLEEP', 0)
      other.begin_db_transaction
      other.execute("LOCK TABLE #{scratch}.trips IN ACCESS SHARE MODE")
    end

    after do
      other.rollback_db_transaction # a no-op (with a notice) when the example already released the lock
      ActiveRecord::Base.connection_pool.checkin(other)
    end

    it 'gives up after its attempts with the rows still there, then drops once the lock is gone' do
      seen = statements { expect { migrate }.to raise_error(StandardError, /lock timeout/i) }

      expect(seen.grep(/\ADROP TABLE/).size).to eq(3)
      expect(connection.select_value('SELECT COUNT(*) FROM trip_emails')).to eq(2)
      expect(connection.select_value('SHOW lock_timeout')).to eq('0')

      other.rollback_db_transaction
      migrate
      expect(leftover_relations).to be_empty
    end
  end
end
