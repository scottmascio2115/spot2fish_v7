# frozen_string_literal: true

# Compares two snapshots written by script/upgrade_path/snapshot.rb, for
# bin/ci-upgrade-path. Standard library only.
#
#   ruby script/upgrade_path/verify_data.rb migrated  <before.json> <after.json>
#   ruby script/upgrade_path/verify_data.rb unchanged <a.json> <b.json>
#   ruby script/upgrade_path/verify_data.rb pruned    <a.json> <b.json>
#
# `migrated` is the check on the migrations themselves. It works out, from the
# BEFORE snapshot and the rules the constraint migrations document, exactly
# which rows may be gone or changed afterwards, and requires the AFTER snapshot
# to be that and nothing else, for every column of every table that existed
# before (but a table the migrations are documented to drop, DROPPED_TABLES,
# may be gone). So a migration that drops one extra row, rewrites a value, or leaves
# a dirty row behind fails here, in any table, not only the ones it was meant
# to touch.
#
# The rules are written a second time below as plain literals for the
# hand-made rows of seed.sql (SENTINELS), so a mistake in the rule code cannot
# quietly agree with the same mistake in a migration.
#
# `unchanged` requires two snapshots to be identical (a second migration run, a
# dry-run rake task). `pruned` allows exactly the throttle logs that
# `rake throttle_logs:prune` is documented to delete.

require 'json'
require_relative '../../lib/us_states'

module UpgradePath
  class DataCheck
    # Tables the migrations create. They must be new, and empty.
    NEW_TABLE = /\A(solid_queue_.+|photo_screenings|skipper_daily_reports|spot_reports|blog_page_views|
                    deleted_catch_uuids)\z/x
    # Columns the migrations add to existing tables, with the value every
    # existing row must have afterwards.
    NEW_COLUMNS = {
      'catches' => { 'trophy_revoked_at' => nil, 'logged_via' => nil, 'client_uuid' => nil,
                     'sent_late' => false, 'caught_at_zone' => nil },
      'spots' => { 'want_to_try' => false },
      'trips' => { 'creator_id' => nil },
      'user_spots' => { 'light_times_seen_at' => nil },
      'users' => { 'failed_attempts' => 0, 'locked_at' => nil, 'email_opt_outs' => [],
                   'winback_email_sent_at' => nil, 'welcome_back_seen_at' => nil,
                   'trophy_beaten_notified_at' => nil, 'spot_patterns_seen_at' => nil,
                   'trip_forecast_seen_at' => nil, 'signup_source' => nil,
                   'share_recheck_done_at' => nil, 'season_review_seen_at' => nil,
                   'my_baits_seen_at' => nil }
    }.freeze
    # The tables holding what anglers wrote. No row of these may change at all,
    # but for the one documented rewrite: a spot's legacy two-letter state code
    # becomes the full name and its updated_at moves forward.
    CONTENT = %w[users spots trips catches trophies posts comments likes recasts follows blocks reports
                 chats messages spot_shares trip_emails throttle_logs device_tokens fishes abraham_histories].freeze
    # Tables a contract-step migration is documented to drop, after the code
    # stopped using them (I-043: S2F-072 stopped all use, S2F-074 drops it;
    # Scott approved deleting its rows 2026-12-17). Add a table here only with
    # that approval.
    DROPPED_TABLES = %w[trip_emails].freeze
    # seed.sql must really contain each kind of dirty row, or passing means nothing.
    MINIMUM_REMOVED = { 'user_spots' => 5_000, 'spot_trips' => 25_000, 'trip_users' => 25_000,
                        'email_prospects' => 10_000 }.freeze
    # More legacy state codes than two batches of NormalizeLegacySpotStateCodes.
    MINIMUM_REWRITTEN_SPOTS = 2_000
    # Stands in for the updated_at of a rewritten spot once it is known to
    # have moved forward (the new value is the time of the run).
    BUMPED = 'bumped'
    PRUNED_THROTTLE_LOGS = [4, 5, 6].freeze

    # The hand-made rows of seed.sql as they must be afterwards, as literals.
    SPOT_TRIPS = [[1, 1], [1, 2], [1, 5], [2, 1], [3, 2], [4, 7], [5, 7], [8, 4]].freeze
    TRIP_USERS = [[1, 2], [2, 1], [2, 2], [2, 3], [4, 3], [5, 2], [7, 2], [7, 3]].freeze
    USER_SPOTS = [1, 2, 3, 4, 7, 8, 9, 10, 11, 12].freeze
    PROSPECTS = [1, 2, 6, 7, 9, 11].freeze
    CONTENT_COUNTS = { 'users' => 10, 'spots' => 4_810, 'trips' => 7, 'catches' => 6, 'trophies' => 4, 'posts' => 5,
                       'comments' => 5, 'likes' => 5, 'follows' => 5, 'blocks' => 1, 'reports' => 5, 'chats' => 3,
                       'messages' => 5, 'throttle_logs' => 7, 'trip_emails' => 3 }.freeze

    def initialize(before, after)
      @before = before
      @after = after
      @failures = []
    end

    attr_reader :failures

    def migrated
      structure
      expected = expected_after_migration
      @before.each_key do |table|
        next if dropped?(table)

        actual = @after.dig(table, 'rows') || []
        actual = bumped_spots(actual) if table == 'spots'
        compare(table, expected.fetch(table), actual)
      end
      new_columns
      new_tables
      seed_is_dirty_enough(expected)
      sentinels
      self
    end

    def unchanged(except: {})
      (@before.keys | @after.keys).each do |table|
        next failures << "#{table}: table exists in only one snapshot" unless @before[table] && @after[table]

        skip = except.fetch(table, [])
        rows = @before[table]['rows'].reject { |row| skip.include?(row['id']) }
        compare(table, rows, @after[table]['rows'], columns: @after[table]['columns'])
      end
      self
    end

    def pruned
      present = @before.dig('throttle_logs', 'rows').map { |row| row['id'] }
      missing = PRUNED_THROTTLE_LOGS - present
      failures << "throttle_logs: rows #{missing} were already gone before the prune" if missing.any?
      unchanged(except: { 'throttle_logs' => PRUNED_THROTTLE_LOGS })
    end

    private

    # Every table and column of the deployed schema is still there.
    def structure
      @before.each do |table, data|
        next if dropped?(table)
        next failures << "#{table}: table is gone after the migrations" unless @after[table]

        gone = data['columns'] - @after[table]['columns']
        failures << "#{table}: column(s) #{gone.join(', ')} are gone after the migrations" if gone.any?
      end
    end

    # A table the migrations are documented to drop, and did. While it is
    # still there it is checked like any other.
    def dropped?(table) = DROPPED_TABLES.include?(table) && !@after.key?(table)

    # ---- what the migrations are documented to do --------------------------

    def expected_after_migration
      expected = @before.transform_values { |data| data['rows'] }
      expected['user_spots'] = keep_lowest_id(expected['user_spots'], %w[user_id spot_id])
      expected['spot_trips'] = clean_join(expected['spot_trips'], 'spot_id' => 'spots', 'trip_id' => 'trips')
      expected['trip_users'] = clean_join(expected['trip_users'], 'trip_id' => 'trips', 'user_id' => 'users')
      expected['email_prospects'] = merge_prospects(expected['email_prospects'])
      expected['spots'] = normalize_states(expected['spots'])
      expected
    end

    # NormalizeLegacySpotStateCodes: a two-letter US code, in any case and with
    # whitespace around it, becomes the full state name and updated_at moves
    # forward. Every other spot, and every other column, is untouched.
    def normalize_states(rows)
      rows.map do |row|
        next row unless legacy_state?(row)

        row.merge('state' => UsStates.expand(row['state']), 'updated_at' => BUMPED)
      end
    end

    def legacy_state?(row)
      UsStates.expand(row['state']) != row['state']
    end

    # The rewritten spots as they are afterwards, with an updated_at that
    # really moved forward replaced by the marker `normalize_states` expects.
    # One that did not move is left as it is, and so fails the comparison.
    def bumped_spots(rows)
      before = @before.fetch('spots')['rows'].to_h { |row| [row['id'], row] }
      rows.map do |row|
        was = before[row['id']]
        next row unless was && legacy_state?(was) && row['updated_at'].to_s > was['updated_at'].to_s

        row.merge('updated_at' => BUMPED)
      end
    end

    # AddUniqueIndexToUserSpots: one row per pair, the first one written.
    def keep_lowest_id(rows, key)
      rows.group_by { |row| row.values_at(*key) }.map { |_, copies| copies.min_by { |row| row['id'] } }
    end

    # AddNotNullToTripJoinColumns, AddForeignKeysToTripJoinTables,
    # AddUniqueIndexesToTripJoinTables: no NULL side, both parents exist (a
    # soft-deleted parent still exists), one row per pair.
    def clean_join(rows, parents)
      ids = parents.transform_values { |table| @before.fetch(table)['rows'].to_set { |row| row['id'] } }
      rows.select { |row| parents.keys.all? { |column| ids[column].include?(row[column]) } }.uniq
    end

    # AddUniqueIndexToEmailProspectsEmail: rows without an address go; of each
    # exact address the first row stays, unsubscribed if any copy was, with the
    # earliest announcement time any copy had.
    def merge_prospects(rows)
      rows.reject { |row| row['email'].nil? }.group_by { |row| row['email'] }.map do |_, copies|
        survivor = copies.min_by { |row| row['id'] }
        next survivor if copies.one?

        survivor.merge('email_enrolled' => copies.all? { |row| row['email_enrolled'] },
                       'ios_announcement_sent_at' => copies.filter_map { |row| row['ios_announcement_sent_at'] }.min)
      end
    end

    # ---- comparison ---------------------------------------------------------

    # Compares on the columns the table had BEFORE, so an added column does not
    # count as a change (new_columns checks those).
    def compare(table, expected, actual, columns: @before[table]['columns'])
      want = expected.map { |row| row.slice(*columns) }.tally
      have = actual.map { |row| row.slice(*columns) }.tally
      return if want == have

      missing = want.select { |row, count| have.fetch(row, 0) < count }.keys
      extra = have.select { |row, count| want.fetch(row, 0) < count }.keys
      failures << "#{table}: #{missing.size} expected row(s) missing or changed, #{extra.size} unexpected row(s). " \
                  "#{sample('missing', missing)}#{sample('unexpected', extra)}".strip
    end

    # Ids and key columns only: the log of a public repository's CI should not
    # carry row contents, even made-up ones.
    def sample(label, rows)
      return '' if rows.empty?

      keys = rows.first(5).map { |row| row.slice('id', 'user_id', 'spot_id', 'trip_id').compact }
      "#{label}: #{keys.inspect}#{' ...' if rows.size > 5} "
    end

    def new_columns
      NEW_COLUMNS.each do |table, columns|
        next unless @after[table] # reported by `structure`

        columns.each do |column, value|
          if @before[table]['columns'].include?(column)
            next failures << "#{table}.#{column}: already existed before the migrations"
          end
          unless @after[table]['columns'].include?(column)
            next failures << "#{table}.#{column}: missing after the migrations"
          end

          wrong = @after[table]['rows'].count { |row| row[column] != value }
          failures << "#{table}.#{column}: #{wrong} existing row(s) are not #{value.inspect}" if wrong.positive?
        end
      end
      added = @after.to_h do |table, data|
        [table, data['columns'] - (@before.dig(table, 'columns') || data['columns'])]
      end
      added.each do |table, columns|
        unknown = columns - NEW_COLUMNS.fetch(table, {}).keys
        next if unknown.empty?

        failures << "#{table}: unexpected new column(s) #{unknown.join(', ')}; " \
                    'add them to NEW_COLUMNS with the value existing rows get'
      end
    end

    def new_tables
      (@after.keys - @before.keys).each do |table|
        next failures << "#{table}: unexpected new table; teach this check about it" unless table.match?(NEW_TABLE)

        failures << "#{table}: a new table is not empty after the migrations" if @after[table]['rows'].any?
      end
    end

    def seed_is_dirty_enough(expected)
      MINIMUM_REMOVED.each do |table, minimum|
        removed = @before[table]['rows'].size - expected[table].size
        if removed <= minimum
          failures << "#{table}: seed.sql only holds #{removed} row(s) to remove, expected over #{minimum}"
        end
      end
      legacy = @before['spots']['rows'].count { |row| legacy_state?(row) }
      if legacy <= MINIMUM_REWRITTEN_SPOTS
        failures << "spots: seed.sql only holds #{legacy} legacy state code(s), " \
                    "expected over #{MINIMUM_REWRITTEN_SPOTS}"
      end
      CONTENT.each do |table|
        if @before[table]['rows'].empty?
          failures << "#{table}: seed.sql holds no rows, so their survival was not tested"
        end
      end
    end

    # ---- the hand-made rows of seed.sql --------------------------------------

    def sentinels
      rows = ->(table) { @after.dig(table, 'rows') || [] }
      expect('spot_trips', SPOT_TRIPS, rows['spot_trips'].map { |row| row.values_at('spot_id', 'trip_id') }.sort)
      expect('trip_users', TRIP_USERS, rows['trip_users'].map { |row| row.values_at('trip_id', 'user_id') }.sort)
      expect('user_spots ids', USER_SPOTS, rows['user_spots'].map { |row| row['id'] }.sort)
      prospects = rows['email_prospects'].to_h { |row| [row['id'], row] }
      expect('email_prospects ids (hand-made)', PROSPECTS, prospects.keys.select { |id| id < 100_000 }.sort)
      expect('email_prospects ids (bulk)', (100_001..105_100).to_a, prospects.keys.select { |id| id >= 100_000 }.sort)
      expect('email_prospects 2 (merged from 3 and 4)', [false, '2026-06-01T09:00:00'],
             prospects[2]&.values_at('email_enrolled', 'ios_announcement_sent_at'))
      expect('email_prospects 9 (copies identical)', [false, '2026-06-03T08:00:00'],
             prospects[9]&.values_at('email_enrolled', 'ios_announcement_sent_at'))
      expect('email_prospects 1, 6, 7 (still subscribed)', [true, true, true],
             prospects.values_at(1, 6, 7).map { |row| row&.fetch('email_enrolled') })
      bulk = prospects.select { |id, _| id >= 100_000 }.values
      expect('bulk prospects unsubscribed', 5_100, bulk.count { |row| !row['email_enrolled'] })
      states = rows['spots'].to_h { |row| [row['id'], row['state']] }
      expect('legacy state codes rewritten to full names (and "N/A" left alone)',
             %w[Florida Texas California N/A], states.values_at(2, 3, 4, 9))
      # The bulk rows cycle through eight spellings: four legacy codes, four look-alikes.
      expect('bulk legacy state codes',
             ['Washington', 'Oregon', 'North Carolina', 'QC', 'ZZ', 'Georgia', '', 'New York'],
             states.values_at(*200_001..200_008))
      expect('spots still carrying a two-letter US code', 0,
             states.values.count { |state| UsStates.expand(state) != state })
      expect('bulk spots by state', { 'Washington' => 600, 'Oregon' => 600, 'North Carolina' => 600, 'New York' => 600,
                                      'QC' => 600, 'ZZ' => 600, 'Georgia' => 600, '' => 600 },
             states.select { |id, _| id > 200_000 }.values.tally)
      # A dropped table's seed rows are counted before the migrations, so the
      # drop is still shown to have run over real rows.
      CONTENT_COUNTS.each do |table, count|
        seeded = dropped?(table) ? @before.dig(table, 'rows') || [] : rows[table]
        expect("#{table} row count", count, seeded.size)
      end
    end

    def expect(what, expected, actual)
      return if expected == actual

      failures << "#{what}: expected #{expected.inspect[0, 200]}, got #{actual.inspect[0, 200]}"
    end
  end
end

if $PROGRAM_NAME == __FILE__
  mode, first, second = ARGV
  abort 'usage: verify_data.rb migrated|unchanged|pruned <first.json> <second.json>' unless second
  check = UpgradePath::DataCheck.new(JSON.parse(File.read(first)), JSON.parse(File.read(second)))
  case mode
  when 'migrated' then check.migrated
  when 'unchanged' then check.unchanged
  when 'pruned' then check.pruned
  else abort "unknown mode #{mode}"
  end
  if check.failures.any?
    warn "FAILED (#{mode}):"
    check.failures.each { |failure| warn "  - #{failure}" }
    exit 1
  end
  puts "ok: data #{mode} as expected (#{first} -> #{second})"
end
