# frozen_string_literal: true

require 'rails_helper'

# Isolation as in add_logged_via_to_catches_spec.rb: the migration runs outside
# a transaction, in a throwaway Postgres schema the connection's search_path
# points at. The suite's own tables are never touched.
module AddClientUuidAndSentLateToCatchesSpec
  SCRATCH = 'add_client_uuid_and_sent_late_to_catches_spec'
  # Looked up by name, so that before the migration exists this spec fails on
  # the missing migration rather than on a LoadError for the whole file.
  FILE = Rails.root.glob('db/migrate/*_add_client_uuid_and_sent_late_to_catches.rb').first
  require FILE if FILE

  # Just enough of catches, as it was before this migration, with rows.
  PRE_MIGRATION_DDL = <<~SQL.squish
    CREATE TABLE catches (id bigserial PRIMARY KEY, user_id bigint NOT NULL, logged_via varchar,
                          updated_at timestamp NOT NULL);
    INSERT INTO catches (user_id, logged_via, updated_at)
    VALUES (1, NULL, '2026-01-01'), (1, 'bite_mode', '2026-01-02'), (2, NULL, '2026-01-03');
  SQL

  def self.migration_class = defined?(AddClientUuidAndSentLateToCatches) ? AddClientUuidAndSentLateToCatches : nil
end

RSpec.describe 'AddClientUuidAndSentLateToCatches migration', :without_transaction do
  self.use_transactional_tests = false

  let(:scratch) { AddClientUuidAndSentLateToCatchesSpec::SCRATCH }
  let(:connection) { ActiveRecord::Base.lease_connection }
  let(:index) { 'index_catches_on_user_id_and_client_uuid' }
  let(:migration_class) { AddClientUuidAndSentLateToCatchesSpec.migration_class }

  after(:all) do
    connection = ActiveRecord::Base.lease_connection
    scratch = AddClientUuidAndSentLateToCatchesSpec::SCRATCH
    leftovers = [
      connection.select_value("SELECT nspname FROM pg_namespace WHERE nspname = '#{scratch}'"),
      connection.select_value('SHOW search_path')[scratch]
    ].compact
    raise "client-uuid migration spec did not restore the database: #{leftovers.inspect}" if leftovers.any?
  end

  around do |example|
    original_path = connection.schema_search_path
    connection.execute("DROP SCHEMA IF EXISTS #{scratch} CASCADE")
    connection.execute("CREATE SCHEMA #{scratch}")
    connection.schema_search_path = scratch
    connection.execute(AddClientUuidAndSentLateToCatchesSpec::PRE_MIGRATION_DDL)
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
    expect(migration_class).not_to be_nil, 'db/migrate/*_add_client_uuid_and_sent_late_to_catches.rb is missing'
    quietly { migration_class.new.migrate(direction) }
  end

  def quietly
    original = $stdout
    $stdout = StringIO.new
    yield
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

  # name => [definition, valid]
  def indexes
    connection.select_rows(<<~SQL.squish).to_h { |name, *rest| [name, rest] }
      SELECT c.relname, pg_get_indexdef(i.indexrelid), i.indisvalid
      FROM pg_index i JOIN pg_class c ON c.oid = i.indexrelid
      WHERE c.relnamespace = '#{scratch}'::regnamespace
    SQL
  end

  def rows = connection.select_rows('SELECT id, user_id, logged_via, updated_at FROM catches ORDER BY id')

  def insert(user_id, uuid)
    connection.execute("INSERT INTO catches (user_id, client_uuid, updated_at) VALUES (#{user_id}, '#{uuid}', now())")
  end

  it 'adds the columns and unique index, reverses, reruns' do
    columns_before = columns
    indexes_before = indexes
    rows_before = rows

    2.times { migrate }

    expect(columns.except('client_uuid', 'sent_late')).to eq(columns_before)
    expect(columns['client_uuid']).to eq(['uuid', 'YES', nil])
    expect(columns['sent_late']).to eq(%w[boolean NO false])
    expect(rows).to eq(rows_before)
    expect(connection.select_rows('SELECT client_uuid, sent_late FROM catches').uniq).to eq([[nil, false]])
    expect(indexes.keys - indexes_before.keys).to eq([index])
    expect(indexes[index]).to match([a_string_matching(/\ACREATE UNIQUE INDEX .*\(user_id, client_uuid\)\z/), true])

    2.times { migrate(:down) }

    expect(columns).to eq(columns_before)
    expect(indexes).to eq(indexes_before)
    expect(rows).to eq(rows_before)

    migrate
    expect(indexes).to have_key(index)
  end

  it 'refuses the same uuid twice for one angler, in any spelling, and allows it for another' do
    migrate
    insert(1, 'a0b1c2d3-0000-4000-8000-00000000000a')

    expect { insert(2, 'a0b1c2d3-0000-4000-8000-00000000000a') }.not_to raise_error
    expect { insert(1, 'A0B1C2D3-0000-4000-8000-00000000000A') }.to raise_error(ActiveRecord::RecordNotUnique)
  end

  it 'runs outside a DDL transaction' do
    expect(migration_class&.disable_ddl_transaction).to be(true)
  end
end
