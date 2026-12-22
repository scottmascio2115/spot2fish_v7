# frozen_string_literal: true

require 'rails_helper'

migration_file = Rails.root.glob('db/migrate/*_create_spot_reports.rb').first
require migration_file if migration_file

# Isolation as in add_spot_patterns_seen_at_to_users_spec.rb: the migration
# runs outside a transaction, in a throwaway Postgres schema the connection's
# search_path points at. The suite's own tables are never touched.
module CreateSpotReportsSpec
  SCRATCH = 'create_spot_reports_spec'

  # Just enough of users and spots, as they are before this migration, with rows.
  PRE_MIGRATION_DDL = <<~SQL.squish
    CREATE TABLE users (id bigserial PRIMARY KEY, email varchar NOT NULL);
    CREATE TABLE spots (id bigserial PRIMARY KEY, name varchar);
    INSERT INTO users (email) VALUES ('a@example.test'), ('b@example.test');
    INSERT INTO spots (name) VALUES ('Pier'), ('Ramp');
  SQL

  def self.migration = Object.const_get(:CreateSpotReports)
end

RSpec.describe 'CreateSpotReports migration', :without_transaction do
  self.use_transactional_tests = false

  let(:scratch) { CreateSpotReportsSpec::SCRATCH }
  let(:connection) { ActiveRecord::Base.lease_connection }

  after(:all) do
    connection = ActiveRecord::Base.lease_connection
    scratch = CreateSpotReportsSpec::SCRATCH
    leftovers = [
      connection.select_value("SELECT nspname FROM pg_namespace WHERE nspname = '#{scratch}'"),
      connection.select_value('SHOW search_path')[scratch],
      connection.select_value('SHOW lock_timeout').then { |value| value unless value == '0' }
    ].compact
    raise "create-spot-reports migration spec did not restore the database: #{leftovers.inspect}" if leftovers.any?
  end

  around do |example|
    original_path = connection.schema_search_path
    connection.execute("DROP SCHEMA IF EXISTS #{scratch} CASCADE")
    connection.execute("CREATE SCHEMA #{scratch}")
    connection.schema_search_path = scratch
    connection.execute(CreateSpotReportsSpec::PRE_MIGRATION_DDL)
    # A migration that waits for a lock for ever would hang the suite: fail instead.
    connection.execute("SET statement_timeout = '15s'")
    example.run
  ensure
    connection.execute('RESET statement_timeout')
    connection.schema_search_path = original_path
    connection.execute("DROP SCHEMA IF EXISTS #{scratch} CASCADE")
    connection.schema_cache.clear!
  end

  def migrate(direction = :up)
    original = $stdout
    $stdout = StringIO.new
    CreateSpotReportsSpec.migration.new.migrate(direction)
  ensure
    $stdout = original
  end

  def table_exists?
    connection.select_value(<<~SQL.squish).present?
      SELECT 1 FROM information_schema.tables WHERE table_schema = '#{scratch}' AND table_name = 'spot_reports'
    SQL
  end

  # name => [data_type, is_nullable, character_maximum_length, numeric_precision, numeric_scale, column_default]
  def columns(table = 'spot_reports')
    connection.select_rows(<<~SQL.squish).to_h { |name, *rest| [name, rest] }
      SELECT column_name, data_type, is_nullable, character_maximum_length, numeric_precision, numeric_scale,
             column_default
      FROM information_schema.columns
      WHERE table_schema = '#{scratch}' AND table_name = '#{table}'
    SQL
  end

  # index name => definition columns
  def indexes
    connection.select_rows(<<~SQL.squish).to_h
      SELECT indexname, substring(indexdef from '\\((.*)\\)') FROM pg_indexes
      WHERE schemaname = '#{scratch}' AND tablename = 'spot_reports'
    SQL
  end

  # [column, referenced table, on-delete action ('c' = cascade), validated]
  def foreign_keys
    connection.select_rows(<<~SQL.squish).sort
      SELECT a.attname, ref.relname, c.confdeltype, c.convalidated
      FROM pg_constraint c
      JOIN pg_class t ON t.oid = c.conrelid
      JOIN pg_namespace n ON n.oid = t.relnamespace
      JOIN pg_class ref ON ref.oid = c.confrelid
      JOIN pg_attribute a ON a.attrelid = c.conrelid AND a.attnum = ANY (c.conkey)
      WHERE c.contype = 'f' AND n.nspname = '#{scratch}' AND t.relname = 'spot_reports'
    SQL
  end

  it 'creates the table, its indexes and cascading foreign keys' do
    users_before = columns('users')
    spots_before = columns('spots')

    migrate

    expect(columns).to eq(
      'id' => ['bigint', 'NO', nil, 64, 0, "nextval('spot_reports_id_seq'::regclass)"],
      'spot_id' => ['bigint', 'NO', nil, 64, 0, nil],
      'user_id' => ['bigint', 'NO', nil, 64, 0, nil],
      'bite' => ['integer', 'NO', nil, 32, 0, nil],
      'note' => ['character varying', 'YES', 140, nil, nil, nil],
      'ice_thickness_in' => ['numeric', 'YES', nil, 4, 1, nil],
      'created_at' => ['timestamp without time zone', 'NO', nil, nil, nil, nil],
      'updated_at' => ['timestamp without time zone', 'NO', nil, nil, nil, nil]
    )
    expect(connection.select_value('SELECT COUNT(*) FROM spot_reports')).to eq(0)
    expect(indexes).to eq(
      'spot_reports_pkey' => 'id',
      'index_spot_reports_on_spot_id_and_created_at' => 'spot_id, created_at',
      'index_spot_reports_on_user_id_and_created_at' => 'user_id, created_at'
    )
    expect(foreign_keys).to eq([['spot_id', 'spots', 'c', true], ['user_id', 'users', 'c', true]])
    expect(columns('users')).to eq(users_before)
    expect(columns('spots')).to eq(spots_before)
  end

  it 'deletes reports with their spot and with their angler' do
    migrate
    connection.execute(<<~SQL.squish)
      INSERT INTO spot_reports (spot_id, user_id, bite, created_at, updated_at)
      VALUES (1, 1, 2, now(), now()), (2, 2, 3, now(), now()), (2, 1, 0, now(), now())
    SQL

    connection.execute('DELETE FROM spots WHERE id = 1')
    expect(connection.select_rows('SELECT spot_id, user_id FROM spot_reports ORDER BY id')).to eq([[2, 2], [2, 1]])

    connection.execute('DELETE FROM users WHERE id = 1')
    expect(connection.select_rows('SELECT spot_id, user_id FROM spot_reports ORDER BY id')).to eq([[2, 2]])
  end

  it 'rolls back cleanly' do
    users_before = columns('users')

    migrate
    migrate(:down)

    expect(table_exists?).to be(false)
    expect(columns('users')).to eq(users_before)
    migrate
    expect(table_exists?).to be(true)
  end

  it 'takes its locks with a timeout, outside a DDL transaction' do
    expect(CreateSpotReportsSpec.migration.disable_ddl_transaction).to be(true)
    expect(CreateSpotReportsSpec.migration.include?(DbIntegrity::SafeConstraints)).to be(true)

    timeouts = []
    subscriber = ActiveSupport::Notifications.subscribe('sql.active_record') do |*, payload|
      timeouts << connection.select_value('SHOW lock_timeout') if payload[:sql].match?(/\ACREATE TABLE/i)
    end
    begin
      migrate
    ensure
      ActiveSupport::Notifications.unsubscribe(subscriber)
    end

    expect(timeouts).to eq([DbIntegrity::SafeConstraints::LOCK_TIMEOUT])
  end
end
