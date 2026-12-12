# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('db/migrate/20261212120000_index_catches_and_user_spots_on_user_id_and_created_at.rb')

# The win-back questions ("when was this angler's last catch or saved spot",
# "who was active in week W") filter on user_id and range on created_at.
# These two composite indexes keep them off a sequential scan.
#
# Isolation as in lookup_indexes_and_lock_timeouts_spec.rb: the migration runs
# outside a transaction, in a throwaway Postgres schema the connection's
# search_path points at. The suite's own tables are never touched.
module ActivityTimestampIndexesSpec
  SCRATCH = 'activity_timestamp_indexes_spec'

  # Just enough of each table, as it was before this migration, with rows.
  PRE_MIGRATION_DDL = <<~SQL.squish
    CREATE TABLE catches (id bigserial PRIMARY KEY, user_id bigint NOT NULL,
                          created_at timestamp(6) NOT NULL DEFAULT now());
    CREATE TABLE user_spots (id bigserial PRIMARY KEY, user_id bigint NOT NULL,
                             created_at timestamp(6) NOT NULL DEFAULT now());
    INSERT INTO catches (user_id) VALUES (1), (2);
    INSERT INTO user_spots (user_id) VALUES (1), (2);
  SQL

  # table => index name
  INDEXES = {
    'catches' => 'index_catches_on_user_id_and_created_at',
    'user_spots' => 'index_user_spots_on_user_id_and_created_at'
  }.freeze
end

RSpec.describe IndexCatchesAndUserSpotsOnUserIdAndCreatedAt, :without_transaction do
  self.use_transactional_tests = false

  let(:scratch) { ActivityTimestampIndexesSpec::SCRATCH }
  let(:indexes) { ActivityTimestampIndexesSpec::INDEXES }
  let(:connection) { ActiveRecord::Base.lease_connection }

  after(:all) do
    connection = ActiveRecord::Base.lease_connection
    scratch = ActivityTimestampIndexesSpec::SCRATCH
    leftovers = [
      connection.select_value("SELECT nspname FROM pg_namespace WHERE nspname = '#{scratch}'"),
      connection.select_value('SHOW search_path')[scratch]
    ].compact
    raise "activity timestamp index spec did not restore the database: #{leftovers.inspect}" if leftovers.any?
  end

  around do |example|
    original_path = connection.schema_search_path
    connection.execute("DROP SCHEMA IF EXISTS #{scratch} CASCADE")
    connection.execute("CREATE SCHEMA #{scratch}")
    connection.schema_search_path = scratch
    connection.execute(ActivityTimestampIndexesSpec::PRE_MIGRATION_DDL)
    # A migration that waits for a lock for ever would hang the suite: fail instead.
    connection.execute("SET statement_timeout = '15s'")
    example.run
  ensure
    connection.execute('RESET statement_timeout')
    connection.schema_search_path = original_path
    connection.execute("DROP SCHEMA IF EXISTS #{scratch} CASCADE")
    connection.schema_cache.clear!
  end

  # Runs the migration and returns what it logged.
  def migrate(direction = :up)
    captured = StringIO.new
    original = $stdout
    $stdout = captured
    begin
      described_class.new.migrate(direction)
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

  def expected(table, name)
    [true, "CREATE INDEX #{name} ON #{scratch}.#{table} USING btree (user_id, created_at)"]
  end

  # What an interrupted `CREATE INDEX CONCURRENTLY` leaves: an index of that
  # name that exists and is INVALID (the build fails on the first row).
  def plant_invalid_index(table, name)
    expect { connection.execute("CREATE INDEX CONCURRENTLY #{name} ON #{table} ((1 / (id - id)))") }
      .to raise_error(ActiveRecord::StatementInvalid, /division by zero/)
    expect(index(name)&.first).to be(false)
  end

  it 'catches and user_spots are indexed on user_id and created_at' do
    migrate

    indexes.each { |table, name| expect(index(name)).to eq(expected(table, name)) }
  end

  it 'lists both indexes in db/schema.rb, non-unique' do
    schema = Rails.root.join('db/schema.rb').read

    indexes.each_value do |name|
      expect(schema).to include(%(t.index ["user_id", "created_at"], name: "#{name}"\n))
    end
  end

  it 'builds concurrently, outside a DDL transaction' do
    statements = []
    callback = ->(*, payload) { statements << payload[:sql] if payload[:sql].start_with?('CREATE INDEX') }
    ActiveSupport::Notifications.subscribed(callback, 'sql.active_record') { migrate }

    expect(described_class.disable_ddl_transaction).to be(true)
    expect(statements.size).to eq(2)
    expect(statements).to all(start_with('CREATE INDEX CONCURRENTLY'))
  end

  it 'rebuilds an invalid leftover index' do
    indexes.each { |table, name| plant_invalid_index(table, name) }

    log = migrate

    indexes.each do |table, name|
      expect(log).to include("#{table}: dropping INVALID index #{name} left by a failed build")
      expect(index(name)).to eq(expected(table, name))
    end
  end

  it 'leaves valid indexes alone on a second run' do
    migrate
    oids = indexes.values.map { |name| connection.select_value("SELECT '#{scratch}.#{name}'::regclass::oid") }

    expect(migrate).not_to include('dropping INVALID')
    expect(indexes.values.map { |name| connection.select_value("SELECT '#{scratch}.#{name}'::regclass::oid") })
      .to eq(oids)
  end

  it 'rolls back, and rolls back again, without error, keeping the older indexes' do
    connection.execute('CREATE INDEX index_catches_on_user_id ON catches (user_id)')
    migrate

    2.times { migrate(:down) }

    indexes.each_value { |name| expect(index(name)).to be_nil }
    expect(index('index_catches_on_user_id')&.first).to be(true)
  end
end
