# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('db/migrate/20261213100000_add_welcome_back_seen_at_to_users.rb')

# Isolation as in add_email_preferences_to_users_spec.rb: the migration runs
# outside a transaction, in a throwaway Postgres schema the connection's
# search_path points at. The suite's own tables are never touched.
module AddWelcomeBackSeenAtToUsersSpec
  SCRATCH = 'add_welcome_back_seen_at_to_users_spec'

  # Just enough of users, as it was before this migration, with rows.
  PRE_MIGRATION_DDL = <<~SQL.squish
    CREATE TABLE users (id bigserial PRIMARY KEY, email varchar NOT NULL);
    INSERT INTO users (email) VALUES ('one@example.com'), ('two@example.com');
  SQL
end

RSpec.describe AddWelcomeBackSeenAtToUsers, :without_transaction do
  self.use_transactional_tests = false

  let(:scratch) { AddWelcomeBackSeenAtToUsersSpec::SCRATCH }
  let(:connection) { ActiveRecord::Base.lease_connection }

  after(:all) do
    connection = ActiveRecord::Base.lease_connection
    scratch = AddWelcomeBackSeenAtToUsersSpec::SCRATCH
    leftovers = [
      connection.select_value("SELECT nspname FROM pg_namespace WHERE nspname = '#{scratch}'"),
      connection.select_value('SHOW search_path')[scratch]
    ].compact
    raise "welcome-back migration spec did not restore the database: #{leftovers.inspect}" if leftovers.any?
  end

  around do |example|
    original_path = connection.schema_search_path
    connection.execute("DROP SCHEMA IF EXISTS #{scratch} CASCADE")
    connection.execute("CREATE SCHEMA #{scratch}")
    connection.schema_search_path = scratch
    connection.execute(AddWelcomeBackSeenAtToUsersSpec::PRE_MIGRATION_DDL)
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
      WHERE table_schema = '#{scratch}' AND table_name = 'users'
    SQL
  end

  it 'adds a nullable datetime with no default, leaves existing rows NULL, and reverses' do
    before = columns

    migrate

    after = columns
    expect(after.keys - before.keys).to eq(['welcome_back_seen_at'])
    expect(after['welcome_back_seen_at']).to eq(['timestamp without time zone', 'YES', nil])
    expect(connection.select_values('SELECT welcome_back_seen_at FROM users')).to eq([nil, nil])

    2.times { migrate(:down) }

    expect(columns).to eq(before)
  end

  it 'runs outside a DDL transaction and is a no-op on a second run' do
    migrate

    expect(described_class.disable_ddl_transaction).to be(true)
    expect { migrate }.not_to raise_error
  end
end
