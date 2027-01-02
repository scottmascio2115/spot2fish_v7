# frozen_string_literal: true

require 'rails_helper'
require 'open3'

# A deploy that goes wrong is undone by putting the old code back; the database
# stays migrated (docs/deploy_runbook.md). Rolling the migrations back as well
# is the last resort, and nobody will be reading migration files when it is
# needed. So every migration added since the release production runs
# (db/rollback_safety.yml) either rolls back and forward again here, on a
# database with rows in every table it touches, or is listed as irreversible
# with a reason.
#
# The round trip runs the real migrator in a child process against a scratch
# database of its own (script/rollback_safety/migration_roundtrip.rb): the
# migrations build indexes concurrently and drop tables, which must not happen
# on the connection the suite is using.
RSpec.describe 'rolling back the migrations added since the deployed release', :without_transaction do
  self.use_transactional_tests = false

  config = YAML.load_file(Rails.root.join('db/rollback_safety.yml'))
  deployed = config.fetch('deployed_schema_version').to_i
  irreversible = config.fetch('irreversible_migrations')
  files = Rails.root.glob('db/migrate/*.rb').index_by { |file| file.basename.to_s[/\A\d+/].to_i }
  newer = files.keys.select { |version| version > deployed }.sort

  # The suite's own connection settings with the database name swapped.
  def self.scratch_url(database)
    settings = ActiveRecord::Base.connection_db_config.configuration_hash
    login = [settings[:username], settings[:password]].compact.map { |part| CGI.escape(part.to_s) }.join(':')
    URI::Generic.build(scheme: 'postgres', host: settings[:host] || '', port: settings[:port],
                       userinfo: login.presence, path: "/#{database}").to_s
  end

  def self.run_round_trip(database)
    output, status = Open3.capture2e(
      { 'RAILS_ENV' => 'test', 'DATABASE_URL' => scratch_url(database) },
      'bin/rails', 'runner', 'script/rollback_safety/migration_roundtrip.rb', chdir: Rails.root.to_s
    )
    raise "migration round trip failed (exit #{status.exitstatus}):\n#{output.last(4000)}" unless status.success?

    JSON.parse(output[/^RESULT (.+)$/, 1])
  end

  # One round trip for the whole file: it boots the app in a child process.
  before(:all) do
    connection = ActiveRecord::Base.lease_connection
    database = "#{ActiveRecord::Base.connection_db_config.database}_migration_roundtrip"
    quoted = connection.quote_table_name(database)
    connection.execute("DROP DATABASE IF EXISTS #{quoted}")
    connection.execute("CREATE DATABASE #{quoted}")
    @result = self.class.run_round_trip(database)
  ensure
    connection.execute("DROP DATABASE IF EXISTS #{quoted}")
  end

  let(:result) { @result }

  it 'knows which schema the deployed release has' do
    expect(files).to include(deployed)
    expect(config.fetch('deployed_release')).to match(/\A\h{40}\z/)
  end

  it 'gives a reason for every migration it declares irreversible' do
    expect(irreversible.keys.map(&:to_i) - newer).to be_empty
    expect(irreversible.values).to all(be_a(String).and(match(/\S.{20,}/)))
  end

  it 'covers every migration that is newer than the deployed release and not declared irreversible' do
    reversible = newer - irreversible.keys.map(&:to_i)
    reachable = reversible.select { |version| version > irreversible.keys.map(&:to_i).max.to_i }

    expect(newer).not_to be_empty
    expect(reversible - reachable).to be_empty, 'a reversible migration sits below an irreversible one: ' \
                                                'its down can never be reached, declare it too'
    expect(result['newer_migrations']).to eq(reachable)
  end

  it 'rolls them all back: the added tables, columns, constraints and unique indexes are gone' do
    # S2F-074 drops a table, so its down brings it back, empty; S2F-241 and
    # S2F-251 each add a column, so their down takes it away.
    expect(result['rolled_back']).to eq(
      'version' => [deployed, *irreversible.keys.map(&:to_i)].max,
      'trip_emails_exists' => true,
      'trip_emails_rows' => 0,
      'added_columns_left' => []
    )
  end

  it 'keeps every row through down and up' do
    expect(result['rows_before'].values).to all(be_positive)
    expect(result['rows_rolled_back']).to eq(result['rows_before'])
    expect(result['rows_after']).to eq(result['rows_before'])
  end

  it 'migrates forward again to exactly the schema it started from' do
    expect(result['version_after']).to eq(files.keys.max)
    expect(result['schema_after']).to eq(result['schema_before'])
  end

  # Not a wish: the known price of running `down`. The runbook quotes this
  # list, so a migration that changes it has to change both.
  it 'loses, and only loses, the values held in the columns and tables that down drops' do
    # Dropping trip_emails (S2F-074) is not in the list: it loses its rows in up, not in down.
    expect(result['droppable_before']).to eq('users.season_review_seen_at' => 1, 'users.my_baits_seen_at' => 1)
    expect(result['droppable_after']).to eq('users.season_review_seen_at' => 0, 'users.my_baits_seen_at' => 0)
  end
end
