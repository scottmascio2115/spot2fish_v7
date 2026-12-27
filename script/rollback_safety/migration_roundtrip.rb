# frozen_string_literal: true

# Rolls every migration newer than the deployed release back, then forward
# again, on a seeded scratch database, and prints what happened as JSON.
# Driven by spec/migrations/rollback_roundtrip_spec.rb:
#
#   RAILS_ENV=test DATABASE_URL=<...>_migration_roundtrip \
#     bin/rails runner script/rollback_safety/migration_roundtrip.rb
#
# It runs in its own process against its own database because the migrations
# build indexes concurrently, drop tables and must go through the real
# migrator; none of that belongs on the connection the test suite is using.
# The caller creates the (empty) database and drops it afterwards.

require 'json'
require 'yaml'

module MigrationRoundtrip
  SUFFIX = '_migration_roundtrip'
  CONFIG = YAML.load_file(Rails.root.join('db/rollback_safety.yml'))

  module_function

  def connection = ActiveRecord::Base.lease_connection

  def value(sql) = connection.select_value(sql)

  def dump
    io = StringIO.new
    ActiveRecord::SchemaDumper.dump(ActiveRecord::Base.connection_pool, io)
    # The header carries the schema version, which is the point of the first
    # comparison and noise in the second.
    io.string.sub(/define\(version: [\d_]+\)/, 'define(version: N)')
  end

  # Down stops above the newest migration declared irreversible: nothing below
  # it can be reached.
  def target_version
    [CONFIG.fetch('deployed_schema_version'), *CONFIG.fetch('irreversible_migrations').keys].map(&:to_i).max
  end

  def migrate(version = nil)
    ActiveRecord::Base.connection_pool.migration_context.migrate(version)
    connection.schema_cache.clear!
    ActiveRecord::Base.descendants.each(&:reset_column_information)
  end

  # Rows in every table the migrations touch, written without callbacks (no
  # mail, no jobs). Values in the columns a rollback drops are set, so the
  # report can say what happens to them.
  def seed
    now = Time.current
    user, member = %w[owner member].map do |name|
      User.insert!({ email: "#{name}@example.test", encrypted_password: 'x', failed_attempts: 4, locked_at: now,
                     created_at: now, updated_at: now }).rows.dig(0, 0)
    end
    spot = Spot.insert!({ name: 'Round trip spot', lat: 27.9, long: -82.4, city: 'Tampa', state: 'Florida',
                          created_at: now, updated_at: now }).rows.dig(0, 0)
    trip = Trip.insert!({ name: 'Round trip', start_date: now, end_date: now, creator_id: user,
                          created_at: now, updated_at: now }).rows.dig(0, 0)
    fish = Fish.insert!({ name: 'Round trip bass', created_at: now, updated_at: now }).rows.dig(0, 0)
    UserSpot.insert!({ user_id: user, spot_id: spot, created_at: now, updated_at: now })
    SpotTrip.insert!({ spot_id: spot, trip_id: trip })
    TripUser.insert_all!([{ trip_id: trip, user_id: user }, { trip_id: trip, user_id: member }])
    Catch.insert!({ user_id: user, fish_id: fish, spot_id: spot, caught_at: now, trophy_revoked_at: now,
                    created_at: now, updated_at: now })
    EmailProspect.insert!({ email: 'prospect@example.test', created_at: now, updated_at: now })
    # trip_emails has no model since S2F-072; S2F-074 drops the table.
    connection.execute(ActiveRecord::Base.sanitize_sql(
                         ['INSERT INTO trip_emails (trip_id, email, created_at, updated_at) ' \
                          "VALUES (?, 'guest@example.test', now(), now())", trip]
                       ))
    connection.execute('INSERT INTO solid_queue_jobs (queue_name, class_name, created_at, updated_at) ' \
                       "VALUES ('default', 'WelcomeEmailJob', now(), now())")
  end

  COUNTED = %w[users spots trips fishes user_spots spot_trips trip_users catches email_prospects trip_emails].freeze

  def row_counts = COUNTED.to_h { |table| [table, value("SELECT COUNT(*) FROM #{table}")] }

  # What a rollback throws away: the values in the columns and tables it drops.
  def droppable_values
    {
      'trips.creator_id' => value('SELECT COUNT(*) FROM trips WHERE creator_id IS NOT NULL'),
      'users.failed_attempts' => value('SELECT COUNT(*) FROM users WHERE failed_attempts > 0'),
      'users.locked_at' => value('SELECT COUNT(*) FROM users WHERE locked_at IS NOT NULL'),
      'catches.trophy_revoked_at' => value('SELECT COUNT(*) FROM catches WHERE trophy_revoked_at IS NOT NULL'),
      'solid_queue_jobs' => value('SELECT COUNT(*) FROM solid_queue_jobs')
    }
  end

  def rolled_back_state
    {
      'version' => connection.pool.migration_context.current_version,
      'solid_queue_tables' => connection.tables.grep(/\Asolid_queue_/).size,
      'added_columns_left' => [%w[trips creator_id], %w[users failed_attempts], %w[users locked_at],
                               %w[catches trophy_revoked_at]].select { |t, c| connection.column_exists?(t, c) },
      'unique_indexes_left' => %w[user_spots spot_trips trip_users email_prospects].flat_map do |table|
        connection.indexes(table).select(&:unique).map(&:name)
      end,
      'foreign_keys_left' => %w[spot_trips trip_users].sum { |table| connection.foreign_keys(table).size },
      'email_prospects_email_nullable' => connection.columns('email_prospects').find { |c| c.name == 'email' }.null
    }
  end

  def run
    database = ActiveRecord::Base.connection_db_config.database
    abort "refusing to run on #{database.inspect}: not a #{SUFFIX} database" unless database.end_with?(SUFFIX)

    result = {}
    ActiveRecord::Migration.verbose = false
    ActiveRecord::Tasks::DatabaseTasks.load_schema_current(:ruby)
    connection.schema_cache.clear!
    seed
    result['schema_before'] = dump
    result['rows_before'] = row_counts
    result['droppable_before'] = droppable_values
    result['newer_migrations'] = connection.pool.migration_context.migrations.map(&:version)
                                           .select { |version| version > target_version }

    migrate(target_version)
    result['rolled_back'] = rolled_back_state
    result['rows_rolled_back'] = row_counts

    migrate
    result['version_after'] = connection.pool.migration_context.current_version
    result['schema_after'] = dump
    result['rows_after'] = row_counts
    result['droppable_after'] = droppable_values
    puts "RESULT #{JSON.generate(result)}"
  end
end

MigrationRoundtrip.run
