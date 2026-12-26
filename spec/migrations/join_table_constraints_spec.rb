# frozen_string_literal: true

require 'rails_helper'

Rails.root.glob('db/migrate/2026121119000*.rb').each { |file| require file }
require Rails.root.join('db/migrate/20261212120000_index_catches_and_user_spots_on_user_id_and_created_at.rb')
require Rails.root.join('db/migrate/20261225100000_add_light_times_seen_at_to_user_spots.rb')

# The constraint migrations must run unattended on a database that still holds
# the rows the constraints forbid. Nobody inspects the data first, so this spec
# is the inspection: it rebuilds the tables as they were BEFORE the migrations,
# plants duplicates, orphans and NULLs with raw SQL, runs the real migration
# classes and checks what is left.
#
# Isolation. The migrations build indexes concurrently, which Postgres refuses
# inside a transaction, so these examples cannot use the usual transaction
# wrapper. They never touch the real tables instead: every example works in a
# throwaway Postgres schema that the connection's search_path points at, and
# drops it afterwards. The suite's own schema is not read from or written to
# (the last example checks the two against each other from the catalog).
module JoinConstraintsMigrationSpec
  SCRATCH = 'join_constraints_migration_spec'
  TABLES = %w[user_spots spot_trips trip_users email_prospects].freeze
  MIGRATIONS = [
    AddUniqueIndexToUserSpots, AddNotNullToTripJoinColumns, AddForeignKeysToTripJoinTables,
    AddUniqueIndexesToTripJoinTables, AddUniqueIndexToEmailProspectsEmail
  ].freeze

  # The four tables exactly as db/schema.rb had them before these migrations,
  # plus bare parents for the foreign keys to point at.
  PRE_MIGRATION_DDL = <<~SQL.squish
    CREATE TABLE users (id bigserial PRIMARY KEY);
    CREATE TABLE spots (id bigserial PRIMARY KEY);
    CREATE TABLE trips (id bigserial PRIMARY KEY);

    CREATE TABLE user_spots (
      id bigserial PRIMARY KEY,
      spot_id bigint NOT NULL,
      user_id bigint NOT NULL,
      created_at timestamp(6) NOT NULL,
      updated_at timestamp(6) NOT NULL,
      CONSTRAINT fk_rails_ab6bbd5c38 FOREIGN KEY (spot_id) REFERENCES spots (id),
      CONSTRAINT fk_rails_6d7ed5e0ad FOREIGN KEY (user_id) REFERENCES users (id)
    );
    CREATE INDEX index_user_spots_on_spot_id ON user_spots (spot_id);
    CREATE INDEX index_user_spots_on_user_id ON user_spots (user_id);

    CREATE TABLE spot_trips (spot_id bigint, trip_id bigint);
    CREATE INDEX index_spot_trips_on_spot_id ON spot_trips (spot_id);
    CREATE INDEX index_spot_trips_on_trip_id ON spot_trips (trip_id);

    CREATE TABLE trip_users (trip_id bigint, user_id bigint);
    CREATE INDEX index_trip_users_on_trip_id ON trip_users (trip_id);
    CREATE INDEX index_trip_users_on_user_id ON trip_users (user_id);

    CREATE TABLE email_prospects (
      id bigserial PRIMARY KEY,
      email character varying,
      created_at timestamp(6) NOT NULL,
      updated_at timestamp(6) NOT NULL,
      email_enrolled boolean DEFAULT true NOT NULL,
      ios_announcement_sent_at timestamp(6)
    );
    CREATE INDEX index_email_prospects_on_email ON email_prospects (email);
  SQL
end

RSpec.describe 'join-table constraint migrations', :without_transaction do
  self.use_transactional_tests = false

  let(:scratch) { JoinConstraintsMigrationSpec::SCRATCH }
  let(:tables) { JoinConstraintsMigrationSpec::TABLES }
  let(:migrations) { JoinConstraintsMigrationSpec::MIGRATIONS }
  let(:missing) { 2_000_000_000 } # an id no parent row has
  let(:connection) { ActiveRecord::Base.lease_connection }

  # The rest of the suite runs in this database afterwards: fail loudly if an
  # example left the scratch schema behind or the connection pointed at it.
  after(:all) do
    connection = ActiveRecord::Base.lease_connection
    scratch = JoinConstraintsMigrationSpec::SCRATCH
    leftovers = [
      connection.select_value("SELECT nspname FROM pg_namespace WHERE nspname = '#{scratch}'"),
      connection.select_value('SHOW search_path')[scratch],
      connection.select_value("SELECT to_regclass('public.index_trip_users_on_trip_id_and_user_id') IS NULL OR NULL")
    ].compact
    raise "join-table migration spec did not restore the database: #{leftovers.inspect}" if leftovers.any?
  end

  around do |example|
    original_path = connection.schema_search_path
    connection.execute("DROP SCHEMA IF EXISTS #{scratch} CASCADE")
    connection.execute("CREATE SCHEMA #{scratch}")
    connection.schema_search_path = scratch
    connection.execute(JoinConstraintsMigrationSpec::PRE_MIGRATION_DDL)
    connection.execute('INSERT INTO users (id) VALUES (1), (2), (3)')
    connection.execute('INSERT INTO spots (id) VALUES (1), (2), (3)')
    connection.execute('INSERT INTO trips (id) VALUES (1), (2)')
    example.run
  ensure
    connection.schema_search_path = original_path
    connection.execute("DROP SCHEMA IF EXISTS #{scratch} CASCADE")
    connection.schema_cache.clear!
  end

  # Runs the real migration classes and returns what they logged.
  def migrate(direction, only: migrations)
    list = direction == :up ? only : only.reverse
    captured = StringIO.new
    original = $stdout
    $stdout = captured
    begin
      list.each { |migration| migration.new.migrate(direction) }
    ensure
      $stdout = original
    end
    captured.string
  end

  # Every row of the table, as text, in a stable order.
  def rows(table)
    connection.select_values("SELECT t::text FROM #{table} t ORDER BY 1")
  end

  def pairs(table, first, second)
    connection.select_rows("SELECT #{first}, #{second} FROM #{table} ORDER BY 1 NULLS LAST, 2 NULLS LAST")
  end

  def sql_value(value)
    value.nil? ? 'NULL' : connection.quote(value)
  end

  def join(table, columns, *values)
    tuples = values.map { |pair| "(#{pair.map { |value| sql_value(value) }.join(', ')})" }
    connection.execute("INSERT INTO #{table} (#{columns}) VALUES #{tuples.join(', ')}")
  end

  def user_spot(user_id, spot_id, created_at)
    connection.select_value(
      'INSERT INTO user_spots (user_id, spot_id, created_at, updated_at) ' \
      "VALUES (#{user_id}, #{spot_id}, '#{created_at}', '#{created_at}') RETURNING id"
    )
  end

  def prospect(email, enrolled: true, sent_at: nil)
    connection.select_value(
      'INSERT INTO email_prospects (email, email_enrolled, ios_announcement_sent_at, created_at, updated_at) ' \
      "VALUES (#{sql_value(email)}, #{enrolled}, #{sql_value(sent_at)}, now(), now()) RETURNING id"
    )
  end

  def prospects
    connection.select_rows(
      "SELECT id, email, email_enrolled, to_char(ios_announcement_sent_at, 'YYYY-MM-DD') " \
      'FROM email_prospects ORDER BY id'
    )
  end

  # [name, unique?, valid?] for every index on the table.
  def indexes(table)
    connection.select_rows(<<~SQL.squish)
      SELECT c.relname, i.indisunique, i.indisvalid AND i.indisready
      FROM pg_index i JOIN pg_class c ON c.oid = i.indexrelid
      WHERE i.indrelid = to_regclass('#{table}') AND NOT i.indisprimary ORDER BY 1
    SQL
  end

  # [type, definition, validated?] for every foreign key and check constraint.
  def constraints(table)
    connection.select_rows(<<~SQL.squish)
      SELECT contype, pg_get_constraintdef(oid), convalidated FROM pg_constraint
      WHERE conrelid = to_regclass('#{table}') AND contype IN ('f', 'c') ORDER BY 2
    SQL
  end

  def nullable_columns(table)
    connection.select_values(<<~SQL.squish)
      SELECT attname FROM pg_attribute
      WHERE attrelid = to_regclass('#{table}') AND attnum > 0 AND NOT attisdropped AND NOT attnotnull ORDER BY 1
    SQL
  end

  # Everything the catalog says about the four tables' shape.
  def structure
    tables.index_with { |table| [indexes(table), constraints(table), nullable_columns(table)] }
  end

  def contents
    (tables + %w[users spots trips]).index_with { |table| rows(table) }
  end

  # Duplicates, orphans and NULLs in every table, next to rows that must survive.
  def plant_dirty_data # rubocop:disable Metrics/AbcSize, Metrics/MethodLength -- plants every dirty row in one place so the fixture reads as a list
    @kept_user_spot = user_spot(1, 1, '2020-01-01')
    user_spot(1, 1, '2021-01-01')
    user_spot(1, 1, '2022-01-01')
    @other_user_spots = [user_spot(2, 1, '2020-06-01'), user_spot(1, 2, '2020-07-01')]

    join('spot_trips', 'trip_id, spot_id',
         [1, 1],                               # valid, single
         [1, 2], [1, 2], [1, 2],               # triplicate
         [2, 2],                               # valid: same spot on another trip
         [1, missing],                         # spot gone
         [missing, 1],                         # trip gone
         [missing + 1, missing + 1], [missing + 1, missing + 1], # orphaned on both sides, twice
         [nil, 1], [nil, 1], [1, nil], [nil, nil]) # missing a side

    join('trip_users', 'trip_id, user_id',
         [1, 1],
         [1, 2], [1, 2],
         [2, 1],
         [1, missing],
         [missing, 1], [missing, 1],
         [nil, 3], [2, nil], [2, nil], [nil, nil])

    @merged = prospect('dup@example.com')
    prospect('dup@example.com', enrolled: false)
    prospect('dup@example.com', sent_at: '2026-03-01')
    prospect('dup@example.com', sent_at: '2026-05-01')
    @enrolled = prospect('twice@example.com')
    prospect('twice@example.com')
    @cased = prospect('Twice@example.com')
    @single = prospect('single@example.com', enrolled: false, sent_at: '2026-04-01')
    prospect(nil)
    prospect(nil, enrolled: false)
  end

  context 'when the database holds duplicates, orphans and NULLs' do
    before { plant_dirty_data }

    it 'migrates up, keeping exactly one row per pair and every valid row' do
      migrate(:up)

      expect(connection.select_values('SELECT id FROM user_spots ORDER BY id')).to eq([@kept_user_spot,
                                                                                       *@other_user_spots])
      expect(pairs('spot_trips', 'trip_id', 'spot_id')).to eq([[1, 1], [1, 2], [2, 2]])
      expect(pairs('trip_users', 'trip_id', 'user_id')).to eq([[1, 1], [1, 2], [2, 1]])
      expect([rows('users'), rows('spots'), rows('trips')]).to eq([%w[(1) (2) (3)], %w[(1) (2) (3)], %w[(1) (2)]])
    end

    it 'keeps the first user_spots row of a duplicate set, with its original timestamp' do
      migrate(:up)

      kept = connection.select_value("SELECT to_char(created_at, 'YYYY') FROM user_spots WHERE id = #{@kept_user_spot}")
      expect(kept).to eq('2020')
    end

    it 'merges duplicate prospects into the first row: an opt-out and a sent announcement are never lost' do
      migrate(:up)

      expect(prospects).to eq(
        [
          [@merged, 'dup@example.com', false, '2026-03-01'],
          [@enrolled, 'twice@example.com', true, nil],
          [@cased, 'Twice@example.com', true, nil],
          [@single, 'single@example.com', false, '2026-04-01']
        ]
      )
    end

    it 'logs how many rows each step removed, and nothing about the rows themselves' do
      log = migrate(:up)

      expect(log).to include(
        'user_spots: removed 2 row(s) duplicating (user_id, spot_id)',
        'spot_trips: removed 2 row(s) with a NULL spot_id',
        'spot_trips: removed 2 row(s) with a NULL trip_id',
        'spot_trips: removed 3 row(s) pointing at a missing spots row (spot_id)',
        'spot_trips: removed 1 row(s) pointing at a missing trips row (trip_id)',
        'spot_trips: removed 2 row(s) duplicating (trip_id, spot_id)',
        'trip_users: removed 2 row(s) with a NULL trip_id',
        'trip_users: removed 2 row(s) with a NULL user_id',
        'trip_users: removed 2 row(s) pointing at a missing trips row (trip_id)',
        'trip_users: removed 1 row(s) pointing at a missing users row (user_id)',
        'trip_users: removed 1 row(s) duplicating (trip_id, user_id)',
        'email_prospects: removed 2 row(s) with a NULL email',
        'email_prospects: removed 4 row(s) duplicating (email)'
      )
      expect(log).not_to match(/example\.com|#{missing}/)
    end

    it 'leaves every constraint in place and valid' do
      migrate(:up)

      expect(structure).to eq(
        'user_spots' => [
          [['index_user_spots_on_spot_id', false, true], ['index_user_spots_on_user_id', false, true],
           ['index_user_spots_on_user_id_and_spot_id', true, true]],
          [['f', 'FOREIGN KEY (spot_id) REFERENCES spots(id)', true],
           ['f', 'FOREIGN KEY (user_id) REFERENCES users(id)', true]],
          []
        ],
        'spot_trips' => [
          [['index_spot_trips_on_spot_id', false, true], ['index_spot_trips_on_trip_id', false, true],
           ['index_spot_trips_on_trip_id_and_spot_id', true, true]],
          [['f', 'FOREIGN KEY (spot_id) REFERENCES spots(id) ON DELETE CASCADE', true],
           ['f', 'FOREIGN KEY (trip_id) REFERENCES trips(id) ON DELETE CASCADE', true]],
          []
        ],
        'trip_users' => [
          [['index_trip_users_on_trip_id', false, true], ['index_trip_users_on_trip_id_and_user_id', true, true],
           ['index_trip_users_on_user_id', false, true]],
          [['f', 'FOREIGN KEY (trip_id) REFERENCES trips(id) ON DELETE CASCADE', true],
           ['f', 'FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE', true]],
          []
        ],
        'email_prospects' => [
          [['index_email_prospects_on_email_unique', true, true]],
          [],
          ['ios_announcement_sent_at']
        ]
      )
    end

    it 'makes the database refuse the rows it just removed' do
      migrate(:up)

      expect { join('spot_trips', 'trip_id, spot_id', [1, 1]) }.to raise_error(ActiveRecord::RecordNotUnique)
      expect { join('trip_users', 'trip_id, user_id', [1, 1]) }.to raise_error(ActiveRecord::RecordNotUnique)
      expect { user_spot(1, 1, '2026-01-01') }.to raise_error(ActiveRecord::RecordNotUnique)
      expect { prospect('single@example.com') }.to raise_error(ActiveRecord::RecordNotUnique)
      expect { join('spot_trips', 'trip_id, spot_id', [1, missing]) }.to raise_error(ActiveRecord::InvalidForeignKey)
      expect { join('trip_users', 'trip_id, user_id', [missing, 3]) }.to raise_error(ActiveRecord::InvalidForeignKey)
      expect { join('spot_trips', 'trip_id, spot_id', [nil, 3]) }.to raise_error(ActiveRecord::NotNullViolation)
      expect { join('trip_users', 'trip_id, user_id', [2, nil]) }.to raise_error(ActiveRecord::NotNullViolation)
      expect { prospect(nil) }.to raise_error(ActiveRecord::NotNullViolation)
    end

    it 'removes the join rows with their trip from then on' do
      migrate(:up)

      connection.execute('DELETE FROM trips WHERE id = 1')

      expect(pairs('spot_trips', 'trip_id', 'spot_id')).to eq([[2, 2]])
      expect(pairs('trip_users', 'trip_id', 'user_id')).to eq([[2, 1]])
    end

    it 'is a no-op when run again' do
      migrate(:up)
      before = [contents, structure]

      log = migrate(:up)

      expect([contents, structure]).to eq(before)
      expect(log.scan(/removed (\d+) row/).flatten.uniq).to eq(['0'])
    end

    it 'removes everything in batches when there are more rows than one batch holds' do
      stub_const('DbIntegrity::SafeConstraints::BATCH_SIZE', 2)

      log = migrate(:up)

      expect(pairs('spot_trips', 'trip_id', 'spot_id')).to eq([[1, 1], [1, 2], [2, 2]])
      expect(pairs('trip_users', 'trip_id', 'user_id')).to eq([[1, 1], [1, 2], [2, 1]])
      expect(log).to include('spot_trips: removed 3 row(s) pointing at a missing spots row (spot_id)')
    end

    it 'migrates down again: constraints gone, surviving rows kept, and up still works afterwards' do
      migrate(:up)
      survivors = contents

      migrate(:down)

      expect(structure).to eq(
        'user_spots' => [
          [['index_user_spots_on_spot_id', false, true], ['index_user_spots_on_user_id', false, true]],
          [['f', 'FOREIGN KEY (spot_id) REFERENCES spots(id)', true],
           ['f', 'FOREIGN KEY (user_id) REFERENCES users(id)', true]],
          []
        ],
        'spot_trips' => [
          [['index_spot_trips_on_spot_id', false, true], ['index_spot_trips_on_trip_id', false, true]],
          [], %w[spot_id trip_id]
        ],
        'trip_users' => [
          [['index_trip_users_on_trip_id', false, true], ['index_trip_users_on_user_id', false, true]],
          [], %w[trip_id user_id]
        ],
        'email_prospects' => [[['index_email_prospects_on_email', false, true]], [], %w[email ios_announcement_sent_at]]
      )
      expect(contents).to eq(survivors)

      migrate(:down) # a second down finds nothing to undo
      plant_dirty_data
      migrate(:up)
      expect(pairs('spot_trips', 'trip_id', 'spot_id')).to eq([[1, 1], [1, 2], [2, 2]])
      expect(indexes('trip_users')).to include(['index_trip_users_on_trip_id_and_user_id', true, true])
    end

    context 'when an earlier run failed part-way' do
      it 'drops and rebuilds a unique index that a failed concurrent build left INVALID' do
        expect do
          connection.execute('CREATE UNIQUE INDEX CONCURRENTLY index_spot_trips_on_trip_id_and_spot_id ' \
                             'ON spot_trips (trip_id, spot_id)')
        end.to raise_error(ActiveRecord::RecordNotUnique)
        expect(indexes('spot_trips')).to include(['index_spot_trips_on_trip_id_and_spot_id', true, false])

        log = migrate(:up)

        expect(log).to include('spot_trips: dropping INVALID index index_spot_trips_on_trip_id_and_spot_id')
        expect(indexes('spot_trips')).to include(['index_spot_trips_on_trip_id_and_spot_id', true, true])
        expect(pairs('spot_trips', 'trip_id', 'spot_id')).to eq([[1, 1], [1, 2], [2, 2]])
      end

      it 'rebuilds an INVALID index on the tables that have an id as well' do
        {
          'index_user_spots_on_user_id_and_spot_id' => 'user_spots (user_id, spot_id)',
          'index_email_prospects_on_email_unique' => 'email_prospects (email)'
        }.each do |name, target|
          expect { connection.execute("CREATE UNIQUE INDEX CONCURRENTLY #{name} ON #{target}") }
            .to raise_error(ActiveRecord::RecordNotUnique)
        end

        migrate(:up)

        expect(indexes('user_spots')).to include(['index_user_spots_on_user_id_and_spot_id', true, true])
        expect(indexes('email_prospects')).to eq([['index_email_prospects_on_email_unique', true, true]])
      end

      it 'finishes a run that stopped after adding the unvalidated keys and checks' do
        connection.execute('ALTER TABLE spot_trips ADD CONSTRAINT fk_rails_c5b2a2bf7e ' \
                           'FOREIGN KEY (spot_id) REFERENCES spots (id) ON DELETE CASCADE NOT VALID')
        connection.execute('ALTER TABLE trip_users ADD CONSTRAINT trip_users_user_id_not_null ' \
                           'CHECK (user_id IS NOT NULL) NOT VALID')
        connection.execute('DELETE FROM spot_trips WHERE trip_id IS NULL')
        connection.execute('ALTER TABLE spot_trips ALTER COLUMN trip_id SET NOT NULL')

        migrate(:up)

        expect(pairs('spot_trips', 'trip_id', 'spot_id')).to eq([[1, 1], [1, 2], [2, 2]])
        expect(constraints('spot_trips').map(&:last)).to eq([true, true])
        expect(constraints('trip_users').map(&:first)).to eq(%w[f f])
        expect(nullable_columns('spot_trips') + nullable_columns('trip_users')).to be_empty
      end

      it 'finishes a run that stopped between the steps of one migration' do
        migrate(:up, only: migrations.first(3))
        join('trip_users', 'trip_id, user_id', [2, 1], [2, 1])

        migrate(:up)

        expect(pairs('trip_users', 'trip_id', 'user_id')).to eq([[1, 1], [1, 2], [2, 1]])
        expect(indexes('trip_users')).to include(['index_trip_users_on_trip_id_and_user_id', true, true])
      end
    end

    context 'when the live database gets in the way' do
      it 'cleans up and retries when a duplicate is inserted during the index build' do
        raced = false
        allow_any_instance_of(AddUniqueIndexesToTripJoinTables)
          .to receive(:delete_duplicates).and_wrap_original do |original, table, columns, **options|
          removed = original.call(table, columns, **options)
          unless raced
            raced = true
            join('spot_trips', 'trip_id, spot_id', [2, 2]) # lands after the dedupe, before the build
          end
          removed
        end

        log = migrate(:up)

        expect(log).to include('spot_trips: a duplicate arrived during the index build')
        expect(indexes('spot_trips')).to include(['index_spot_trips_on_trip_id_and_spot_id', true, true])
        expect(pairs('spot_trips', 'trip_id', 'spot_id')).to eq([[1, 1], [1, 2], [2, 2]])
      end

      it 'waits out a lock held by another session instead of failing' do
        stub_const('DbIntegrity::SafeConstraints::LOCK_TIMEOUT', '100ms')
        stub_const('DbIntegrity::SafeConstraints::LOCK_RETRY_SLEEP', 0.2)
        locked = Queue.new
        blocker = Thread.new do
          ActiveRecord::Base.connection_pool.with_connection do |other|
            other.transaction do
              other.execute("LOCK TABLE #{scratch}.spot_trips IN ACCESS EXCLUSIVE MODE")
              locked << true
              # sleep-ok: the lock has to be held for longer than LOCK_TIMEOUT
              # so the migration meets it; a migration that arrives late finds
              # the table free and passes all the same.
              sleep 0.6
            end
          end
        end
        expect(locked.pop(timeout: 5)).to be(true)

        log = migrate(:up, only: [AddNotNullToTripJoinColumns])
        blocker.join

        expect(log).to include('spot_trips: removed 2 row(s) with a NULL spot_id')
        expect(nullable_columns('spot_trips')).to be_empty
        expect(connection.select_value('SHOW lock_timeout')).to eq('0')
      end
    end
  end

  context 'when the data is already clean' do
    it 'adds the constraints and deletes nothing' do
      user_spot(1, 1, '2020-01-01')
      join('spot_trips', 'trip_id, spot_id', [1, 1], [1, 2], [2, 1])
      join('trip_users', 'trip_id, user_id', [1, 1], [1, 2], [2, 1])
      prospect('one@example.com', enrolled: false)
      prospect('two@example.com', sent_at: '2026-02-02')
      before = contents

      log = migrate(:up)

      expect(contents).to eq(before)
      expect(log.scan(/removed (\d+) row/).flatten.uniq).to eq(['0'])
      expect(indexes('spot_trips')).to include(['index_spot_trips_on_trip_id_and_spot_id', true, true])
    end
  end

  # Ties the scratch copy to the real thing: after `up`, the scratch tables
  # must have the same columns, indexes and constraints as the suite's own
  # tables, which were loaded from db/schema.rb. That fails if the tables
  # above drift from the real pre-migration shape, or if schema.rb does not
  # match what the migrations actually produce.
  # Later migrations that change these tables run here too, so the scratch
  # copy reaches the state db/schema.rb records. IndexCatchesAndUserSpots...
  # also indexes catches, which needs only a stand-in table.
  it 'ends with the same columns, indexes and constraints as db/schema.rb' do
    migrate(:up)
    connection.execute('CREATE TABLE catches (id bigserial PRIMARY KEY, user_id bigint, created_at timestamp(6))')
    migrate(:up, only: [IndexCatchesAndUserSpotsOnUserIdAndCreatedAt, AddLightTimesSeenAtToUserSpots])

    expect(shape(scratch)).to eq(shape('public'))
  end

  # Columns, indexes and constraints of the four tables in the given schema,
  # with the schema name itself stripped so two schemas can be compared.
  def shape(schema) # rubocop:disable Metrics/AbcSize, Metrics/MethodLength -- one catalog query per kind of schema object, kept together to compare two schemas
    tables.index_with do |table|
      relation = "to_regclass('#{schema}.#{table}')"
      columns = connection.select_rows(
        'SELECT attname, format_type(atttypid, atttypmod), attnotnull FROM pg_attribute ' \
        "WHERE attrelid = #{relation} AND attnum > 0 AND NOT attisdropped ORDER BY 1"
      )
      indexes = connection.select_rows(
        'SELECT c.relname, i.indisunique, i.indisvalid, pg_get_indexdef(i.indexrelid) ' \
        "FROM pg_index i JOIN pg_class c ON c.oid = i.indexrelid WHERE i.indrelid = #{relation} ORDER BY 1"
      )
      constraints = connection.select_rows(
        'SELECT contype, pg_get_constraintdef(oid), convalidated FROM pg_constraint ' \
        "WHERE conrelid = #{relation} AND contype IN ('f', 'c', 'u') ORDER BY 2"
      )
      [columns,
       indexes.map { |row| row[0..2] + [row[3].sub(/ ON \S+ /, ' ON ')] },
       constraints.map { |row| [row[0], row[1].sub('REFERENCES public.', 'REFERENCES '), row[2]] }]
    end
  end
end
