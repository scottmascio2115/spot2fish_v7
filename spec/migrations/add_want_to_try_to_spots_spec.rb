# frozen_string_literal: true

require 'rails_helper'

# Isolation as in add_logged_via_to_catches_spec.rb: the migration runs outside
# a transaction, in a throwaway Postgres schema the connection's search_path
# points at. The suite's own tables are never touched.
module AddWantToTryToSpotsSpec
  SCRATCH = 'add_want_to_try_to_spots_spec'
  # Looked up by name, so that before the migration exists this spec fails on
  # the missing migration rather than on a LoadError for the whole file.
  FILE = Dir[Rails.root.join('db/migrate/*_add_want_to_try_to_spots.rb')].first
  require FILE if FILE

  # Just enough of spots, as it was before this migration, with rows.
  PRE_MIGRATION_DDL = <<~SQL.squish
    CREATE TABLE spots (id bigserial PRIMARY KEY, name varchar, visibility integer DEFAULT 0 NOT NULL,
                        updated_at timestamp NOT NULL);
    INSERT INTO spots (name, visibility, updated_at) VALUES ('Pier', 0, '2026-01-01'), ('Cove', 2, '2026-01-02');
  SQL

  def self.migration_class = defined?(AddWantToTryToSpots) ? AddWantToTryToSpots : nil
end

RSpec.describe 'AddWantToTryToSpots migration', :without_transaction do
  self.use_transactional_tests = false

  let(:scratch) { AddWantToTryToSpotsSpec::SCRATCH }
  let(:connection) { ActiveRecord::Base.lease_connection }
  let(:migration_class) { AddWantToTryToSpotsSpec.migration_class }

  after(:all) do
    connection = ActiveRecord::Base.lease_connection
    scratch = AddWantToTryToSpotsSpec::SCRATCH
    leftovers = [
      connection.select_value("SELECT nspname FROM pg_namespace WHERE nspname = '#{scratch}'"),
      connection.select_value('SHOW search_path')[scratch]
    ].compact
    raise "want-to-try migration spec did not restore the database: #{leftovers.inspect}" if leftovers.any?
  end

  around do |example|
    original_path = connection.schema_search_path
    connection.execute("DROP SCHEMA IF EXISTS #{scratch} CASCADE")
    connection.execute("CREATE SCHEMA #{scratch}")
    connection.schema_search_path = scratch
    connection.execute(AddWantToTryToSpotsSpec::PRE_MIGRATION_DDL)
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
    expect(migration_class).not_to be_nil, 'db/migrate/*_add_want_to_try_to_spots.rb is missing'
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
      WHERE table_schema = '#{scratch}' AND table_name = 'spots'
    SQL
  end

  def indexes
    connection.select_values("SELECT indexname FROM pg_indexes WHERE schemaname = '#{scratch}'").sort
  end

  it 'adds want_to_try false not null and existing rows read false' do
    before = columns
    rows_before = connection.select_rows('SELECT id, name, visibility, updated_at FROM spots ORDER BY id')
    indexes_before = indexes

    migrate

    after = columns
    expect(after.keys - before.keys).to eq(['want_to_try'])
    expect(after.except('want_to_try')).to eq(before)
    expect(after['want_to_try']).to eq(%w[boolean NO false])
    expect(connection.select_values('SELECT want_to_try FROM spots ORDER BY id')).to eq([false, false])
    expect(connection.select_rows('SELECT id, name, visibility, updated_at FROM spots ORDER BY id')).to eq(rows_before)
    expect(indexes).to eq(indexes_before)
  end

  it 'reverses, twice over' do
    before = columns

    migrate
    2.times { migrate(:down) }

    expect(columns).to eq(before)
  end

  it 'runs outside a DDL transaction and is a no-op on a second run' do
    migrate

    expect(migration_class.disable_ddl_transaction).to be(true)
    expect { migrate }.not_to raise_error
    expect(columns.keys.count('want_to_try')).to eq(1)
  end
end
