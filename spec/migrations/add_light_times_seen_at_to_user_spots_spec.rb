# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('db/migrate/20261225100000_add_light_times_seen_at_to_user_spots.rb')

# Isolation as in add_logged_via_to_catches_spec.rb: the migration runs outside
# a transaction, in a throwaway Postgres schema the connection's search_path
# points at. The suite's own tables are never touched.
module AddLightTimesSeenAtToUserSpotsSpec
  SCRATCH = 'add_light_times_seen_at_to_user_spots_spec'

  # Just enough of user_spots, as it was before this migration, with rows.
  PRE_MIGRATION_DDL = <<~SQL.squish
    CREATE TABLE user_spots (id bigserial PRIMARY KEY, user_id bigint NOT NULL, spot_id bigint NOT NULL,
                             updated_at timestamp NOT NULL);
    CREATE UNIQUE INDEX index_user_spots_on_user_id_and_spot_id ON user_spots (user_id, spot_id);
    INSERT INTO user_spots (user_id, spot_id, updated_at) VALUES (1, 1, '2026-01-01'), (2, 1, '2026-01-02');
  SQL
end

RSpec.describe AddLightTimesSeenAtToUserSpots, :without_transaction do
  self.use_transactional_tests = false

  let(:scratch) { AddLightTimesSeenAtToUserSpotsSpec::SCRATCH }
  let(:connection) { ActiveRecord::Base.lease_connection }

  after(:all) do
    connection = ActiveRecord::Base.lease_connection
    scratch = AddLightTimesSeenAtToUserSpotsSpec::SCRATCH
    leftovers = [
      connection.select_value("SELECT nspname FROM pg_namespace WHERE nspname = '#{scratch}'"),
      connection.select_value('SHOW search_path')[scratch]
    ].compact
    raise "light-times-seen-at migration spec did not restore the database: #{leftovers.inspect}" if leftovers.any?
  end

  around do |example|
    original_path = connection.schema_search_path
    connection.execute("DROP SCHEMA IF EXISTS #{scratch} CASCADE")
    connection.execute("CREATE SCHEMA #{scratch}")
    connection.schema_search_path = scratch
    connection.execute(AddLightTimesSeenAtToUserSpotsSpec::PRE_MIGRATION_DDL)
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
      WHERE table_schema = '#{scratch}' AND table_name = 'user_spots'
    SQL
  end

  def indexes
    connection.select_values("SELECT indexname FROM pg_indexes WHERE schemaname = '#{scratch}'").sort
  end

  def existing_rows = connection.select_rows('SELECT id, user_id, spot_id, updated_at FROM user_spots ORDER BY id')

  it 'adds only a nullable light_times_seen_at and leaves existing rows NULL' do
    before = columns
    rows_before = existing_rows
    indexes_before = indexes

    migrate

    after = columns
    expect(after.keys - before.keys).to eq(['light_times_seen_at'])
    expect(after.except('light_times_seen_at')).to eq(before)
    expect(after['light_times_seen_at']).to eq(['timestamp without time zone', 'YES', nil])
    expect(connection.select_values('SELECT light_times_seen_at FROM user_spots')).to eq([nil, nil])
    expect(existing_rows).to eq(rows_before)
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

    expect(described_class.disable_ddl_transaction).to be(true)
    expect { migrate }.not_to raise_error
    expect(columns.keys.count('light_times_seen_at')).to eq(1)
  end
end
