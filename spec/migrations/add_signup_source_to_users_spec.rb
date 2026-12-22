# frozen_string_literal: true

require 'rails_helper'

# Isolation as in add_logged_via_to_catches_spec.rb: the migration runs outside
# a transaction, in a throwaway Postgres schema the connection's search_path
# points at. The suite's own tables are never touched.
module AddSignupSourceToUsersSpec
  SCRATCH = 'add_signup_source_to_users_spec'
  # Looked up by name, so that before the migration exists this spec fails on
  # the missing migration rather than on a LoadError for the whole file.
  FILE = Rails.root.glob('db/migrate/*_add_signup_source_to_users.rb').first
  require FILE if FILE

  # Just enough of users, as it was before this migration, with rows.
  PRE_MIGRATION_DDL = <<~SQL.squish
    CREATE TABLE users (id bigserial PRIMARY KEY, email varchar NOT NULL, updated_at timestamp NOT NULL,
                        trip_forecast_seen_at timestamp);
    INSERT INTO users (email, updated_at) VALUES ('a@example.test', '2026-01-01'), ('b@example.test', '2026-01-02');
  SQL

  def self.migration_class = defined?(AddSignupSourceToUsers) ? AddSignupSourceToUsers : nil
end

RSpec.describe 'AddSignupSourceToUsers migration', :without_transaction do
  self.use_transactional_tests = false

  let(:scratch) { AddSignupSourceToUsersSpec::SCRATCH }
  let(:connection) { ActiveRecord::Base.lease_connection }
  let(:migration_class) { AddSignupSourceToUsersSpec.migration_class }

  after(:all) do
    connection = ActiveRecord::Base.lease_connection
    scratch = AddSignupSourceToUsersSpec::SCRATCH
    leftovers = [
      connection.select_value("SELECT nspname FROM pg_namespace WHERE nspname = '#{scratch}'"),
      connection.select_value('SHOW search_path')[scratch]
    ].compact
    raise "signup-source migration spec did not restore the database: #{leftovers.inspect}" if leftovers.any?
  end

  around do |example|
    original_path = connection.schema_search_path
    connection.execute("DROP SCHEMA IF EXISTS #{scratch} CASCADE")
    connection.execute("CREATE SCHEMA #{scratch}")
    connection.schema_search_path = scratch
    connection.execute(AddSignupSourceToUsersSpec::PRE_MIGRATION_DDL)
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
    expect(migration_class).not_to be_nil, 'db/migrate/*_add_signup_source_to_users.rb is missing'
    quietly { migration_class.new.migrate(direction) }
  end

  def quietly
    original = $stdout
    $stdout = StringIO.new
    yield
  ensure
    $stdout = original
  end

  # name => [data_type, character_maximum_length, is_nullable, column_default]
  def columns
    connection.select_rows(<<~SQL.squish).to_h { |name, *rest| [name, rest] }
      SELECT column_name, data_type, character_maximum_length, is_nullable, column_default
      FROM information_schema.columns
      WHERE table_schema = '#{scratch}' AND table_name = 'users'
    SQL
  end

  def indexes
    connection.select_values("SELECT indexname FROM pg_indexes WHERE schemaname = '#{scratch}'").sort
  end

  it 'adds a nullable column and rolls back' do
    before = columns
    rows_before = connection.select_rows('SELECT id, email, updated_at FROM users ORDER BY id')
    indexes_before = indexes

    migrate

    after = columns
    expect(after.keys - before.keys).to eq(['signup_source'])
    expect(after.except('signup_source')).to eq(before)
    expect(after['signup_source']).to eq(['character varying', 30, 'YES', nil])
    expect(connection.select_values('SELECT signup_source FROM users')).to eq([nil, nil])
    expect(connection.select_rows('SELECT id, email, updated_at FROM users ORDER BY id')).to eq(rows_before)
    expect(indexes).to eq(indexes_before)

    migrate(:down)

    expect(columns).to eq(before)
    expect(connection.select_rows('SELECT id, email, updated_at FROM users ORDER BY id')).to eq(rows_before)
  end

  it 'is a no-op when rolled back twice' do
    before = columns

    migrate
    2.times { migrate(:down) }

    expect(columns).to eq(before)
  end

  it 'runs outside a DDL transaction and is a no-op on a second run' do
    migrate

    expect(migration_class.disable_ddl_transaction).to be(true)
    expect { migrate }.not_to raise_error
    expect(columns.keys.count('signup_source')).to eq(1)
  end
end
