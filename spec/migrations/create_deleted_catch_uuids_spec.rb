# frozen_string_literal: true

require 'rails_helper'

# Isolation as in create_spot_reports_spec.rb: the migration runs outside a
# transaction, in a throwaway Postgres schema the connection's search_path
# points at. The suite's own tables are never touched.
module CreateDeletedCatchUuidsSpec
  SCRATCH = 'create_deleted_catch_uuids_spec'
  # Looked up by name, so that before the migration exists this spec fails on
  # the missing migration rather than on a LoadError for the whole file.
  FILE = Rails.root.glob('db/migrate/*_create_deleted_catch_uuids.rb').first
  require FILE if FILE

  PRE_MIGRATION_DDL = <<~SQL.squish
    CREATE TABLE users (id bigserial PRIMARY KEY, email varchar NOT NULL);
    INSERT INTO users (email) VALUES ('a@example.test'), ('b@example.test');
  SQL

  def self.migration = Object.const_get(:CreateDeletedCatchUuids)
end

RSpec.describe 'CreateDeletedCatchUuids migration', :without_transaction do
  self.use_transactional_tests = false

  let(:scratch) { CreateDeletedCatchUuidsSpec::SCRATCH }
  let(:connection) { ActiveRecord::Base.lease_connection }

  around do |example|
    original_path = connection.schema_search_path
    connection.execute("DROP SCHEMA IF EXISTS #{scratch} CASCADE")
    connection.execute("CREATE SCHEMA #{scratch}")
    connection.schema_search_path = scratch
    connection.execute(CreateDeletedCatchUuidsSpec::PRE_MIGRATION_DDL)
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
    CreateDeletedCatchUuidsSpec.migration.new.migrate(direction)
  ensure
    $stdout = original
  end

  # name => [data_type, is_nullable]
  def columns(table = 'deleted_catch_uuids')
    connection.select_rows(<<~SQL.squish).to_h { |name, *rest| [name, rest] }
      SELECT column_name, data_type, is_nullable FROM information_schema.columns
      WHERE table_schema = '#{scratch}' AND table_name = '#{table}'
    SQL
  end

  def indexes
    connection.select_rows(<<~SQL.squish)
      SELECT indexdef LIKE 'CREATE UNIQUE%', substring(indexdef from '\\((.*)\\)') FROM pg_indexes
      WHERE schemaname = '#{scratch}' AND tablename = 'deleted_catch_uuids'
    SQL
  end

  def expect_the_table
    expect(columns).to eq('id' => %w[bigint NO], 'user_id' => %w[bigint NO], 'client_uuid' => %w[uuid NO],
                          'deleted_at' => ['timestamp without time zone', 'NO'])
    expect(indexes).to contain_exactly([true, 'id'], [true, 'user_id, client_uuid'])
  end

  def remember(user_id, uuid)
    connection.execute('INSERT INTO deleted_catch_uuids (user_id, client_uuid, deleted_at) ' \
                       "VALUES (#{user_id}, '#{uuid}', now())")
  end

  it 'creates the table with its keys, reverses, reruns' do
    users_before = columns('users')

    migrate
    expect_the_table
    expect(connection.select_value('SELECT COUNT(*) FROM deleted_catch_uuids')).to eq(0)
    migrate
    expect_the_table

    2.times { migrate(:down) }
    expect(columns).to be_empty
    expect(columns('users')).to eq(users_before)

    migrate
    expect_the_table
  end

  it 'keeps one row per angler and uuid, for an angler who exists, and drops it with them' do
    migrate
    uuid = SecureRandom.uuid
    [1, 2].each { |user_id| remember(user_id, uuid) }

    expect { remember(1, uuid) }.to raise_error(ActiveRecord::RecordNotUnique)
    expect { remember(99, uuid) }.to raise_error(ActiveRecord::InvalidForeignKey)
    connection.execute('DELETE FROM users WHERE id = 1')
    expect(connection.select_values('SELECT user_id FROM deleted_catch_uuids')).to eq([2])
  end

  it 'takes its locks with a timeout, outside a DDL transaction' do
    expect(CreateDeletedCatchUuidsSpec.migration.disable_ddl_transaction).to be(true)

    timeouts = []
    record = lambda do |*, payload|
      timeouts << connection.select_value('SHOW lock_timeout') if payload[:sql].match?(/\ACREATE TABLE/i)
    end
    ActiveSupport::Notifications.subscribed(record, 'sql.active_record') { migrate }

    expect(timeouts).to eq([DbIntegrity::SafeConstraints::LOCK_TIMEOUT])
  end
end
