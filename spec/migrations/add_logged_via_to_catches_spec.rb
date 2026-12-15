# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('db/migrate/20261214100000_add_logged_via_to_catches.rb')

# Isolation as in add_email_preferences_to_users_spec.rb: the migration runs
# outside a transaction, in a throwaway Postgres schema the connection's
# search_path points at. The suite's own tables are never touched.
module AddLoggedViaToCatchesSpec
  SCRATCH = 'add_logged_via_to_catches_spec'

  # Just enough of catches, as it was before this migration, with rows and
  # the (user_id, created_at) index the admin panel's query relies on.
  PRE_MIGRATION_DDL = <<~SQL.squish
    CREATE TABLE catches (id bigserial PRIMARY KEY, user_id bigint NOT NULL, created_at timestamp NOT NULL);
    CREATE INDEX index_catches_on_user_id_and_created_at ON catches (user_id, created_at);
    INSERT INTO catches (user_id, created_at) VALUES (1, now()), (2, now());
  SQL
end

RSpec.describe AddLoggedViaToCatches, :without_transaction do
  self.use_transactional_tests = false

  let(:scratch) { AddLoggedViaToCatchesSpec::SCRATCH }
  let(:connection) { ActiveRecord::Base.lease_connection }

  after(:all) do
    connection = ActiveRecord::Base.lease_connection
    scratch = AddLoggedViaToCatchesSpec::SCRATCH
    leftovers = [
      connection.select_value("SELECT nspname FROM pg_namespace WHERE nspname = '#{scratch}'"),
      connection.select_value('SHOW search_path')[scratch]
    ].compact
    raise "logged-via migration spec did not restore the database: #{leftovers.inspect}" if leftovers.any?
  end

  around do |example|
    original_path = connection.schema_search_path
    connection.execute("DROP SCHEMA IF EXISTS #{scratch} CASCADE")
    connection.execute("CREATE SCHEMA #{scratch}")
    connection.schema_search_path = scratch
    connection.execute(AddLoggedViaToCatchesSpec::PRE_MIGRATION_DDL)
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
    described_class.new.migrate(direction)
  ensure
    $stdout = original
  end

  # name => [data_type, is_nullable, column_default]
  def columns
    connection.select_rows(<<~SQL.squish).to_h { |name, *rest| [name, rest] }
      SELECT column_name, data_type, is_nullable, column_default
      FROM information_schema.columns
      WHERE table_schema = '#{scratch}' AND table_name = 'catches'
    SQL
  end

  it 'adds the column as nullable and reverses' do
    before = columns

    migrate

    after = columns
    expect(after.keys - before.keys).to eq(['logged_via'])
    expect(after['logged_via']).to eq(['character varying', 'YES', nil])
    expect(connection.select_values('SELECT logged_via FROM catches')).to eq([nil, nil])

    2.times { migrate(:down) }

    expect(columns).to eq(before)
  end

  # The card says "no index": the panel's query is bounded by the existing
  # (user_id, created_at) index; older rows stay NULL (no backfill).
  it 'adds no index' do
    indexes = -> { connection.select_values("SELECT indexname FROM pg_indexes WHERE schemaname = '#{scratch}'").sort }
    before = indexes.call

    migrate

    expect(indexes.call).to eq(before)
  end

  it 'runs outside a DDL transaction and is a no-op on a second run' do
    migrate

    expect(described_class.disable_ddl_transaction).to be(true)
    expect { migrate }.not_to raise_error
  end
end
