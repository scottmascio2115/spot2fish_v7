# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('db/migrate/20261212130000_add_email_preferences_to_users.rb')

# Isolation as in lookup_indexes_and_lock_timeouts_spec.rb: the migration runs
# outside a transaction, in a throwaway Postgres schema the connection's
# search_path points at. The suite's own tables are never touched.
module AddEmailPreferencesToUsersSpec
  SCRATCH = 'add_email_preferences_to_users_spec'

  # Just enough of users, as it was before this migration, with rows.
  PRE_MIGRATION_DDL = <<~SQL.squish
    CREATE TABLE users (id bigserial PRIMARY KEY, email varchar NOT NULL,
                        email_enrolled boolean DEFAULT true);
    INSERT INTO users (email) VALUES ('one@example.com'), ('two@example.com');
  SQL
end

RSpec.describe AddEmailPreferencesToUsers, :without_transaction do
  self.use_transactional_tests = false

  let(:scratch) { AddEmailPreferencesToUsersSpec::SCRATCH }
  let(:connection) { ActiveRecord::Base.lease_connection }

  after(:all) do
    connection = ActiveRecord::Base.lease_connection
    scratch = AddEmailPreferencesToUsersSpec::SCRATCH
    leftovers = [
      connection.select_value("SELECT nspname FROM pg_namespace WHERE nspname = '#{scratch}'"),
      connection.select_value('SHOW search_path')[scratch]
    ].compact
    raise "email preferences migration spec did not restore the database: #{leftovers.inspect}" if leftovers.any?
  end

  around do |example|
    original_path = connection.schema_search_path
    connection.execute("DROP SCHEMA IF EXISTS #{scratch} CASCADE")
    connection.execute("CREATE SCHEMA #{scratch}")
    connection.schema_search_path = scratch
    connection.execute(AddEmailPreferencesToUsersSpec::PRE_MIGRATION_DDL)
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

  # name => [data_type, udt_name, is_nullable, column_default]
  def columns
    connection.select_rows(<<~SQL.squish).to_h { |name, *rest| [name, rest] }
      SELECT column_name, data_type, udt_name, is_nullable, column_default
      FROM information_schema.columns
      WHERE table_schema = '#{scratch}' AND table_name = 'users'
    SQL
  end

  it 'adds both columns with their defaults and reverses' do
    before = columns

    migrate

    after = columns
    expect(after.keys - before.keys).to contain_exactly('email_opt_outs', 'winback_email_sent_at')
    expect(after['email_opt_outs']).to eq(['ARRAY', '_varchar', 'NO', "'{}'::character varying[]"])
    expect(after['winback_email_sent_at']).to eq(['timestamp without time zone', 'timestamp', 'YES', nil])
    expect(connection.select_rows('SELECT email_opt_outs, winback_email_sent_at FROM users'))
      .to eq([['{}', nil], ['{}', nil]])

    2.times { migrate(:down) }

    expect(columns).to eq(before)
  end

  it 'runs outside a DDL transaction and is a no-op on a second run' do
    migrate

    expect(described_class.disable_ddl_transaction).to be(true)
    expect { migrate }.not_to raise_error
  end

  it 'lists both columns in db/schema.rb' do
    schema = Rails.root.join('db/schema.rb').read

    expect(schema).to include('t.string "email_opt_outs", default: [], null: false, array: true')
    expect(schema).to include('t.datetime "winback_email_sent_at"')
  end
end
