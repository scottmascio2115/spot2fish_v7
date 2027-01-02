# frozen_string_literal: true

require 'spec_helper'
require_relative '../../script/upgrade_path/verify_data'

# bin/ci-upgrade-path snapshots every table before and after the migrations and
# hands both to this check. These examples are its negative controls: a
# migration that loses a row, changes a value, or leaves a dirty row behind
# must fail it. (That the real migrations pass it is what the Upgrade path
# workflow shows.)
RSpec.describe UpgradePath::DataCheck do
  def table(columns, rows) = { 'columns' => columns, 'rows' => rows.map { |values| columns.zip(values).to_h } }

  let(:before) do
    {
      'users' => table(%w[id email], [[1, 'a@example.test'], [2, 'b@example.test']]),
      'spots' => table(%w[id name state updated_at],
                       [[1, 'Pier', 'FL', '2026-01-01T00:00:00'], [2, 'Cove', nil, '2026-01-01T00:00:00'],
                        [3, 'Dock', 'Florida', '2026-01-01T00:00:00'], [4, 'Quay', ' tx ', '2026-01-01T00:00:00'],
                        [5, 'Wharf', 'QC', '2026-01-01T00:00:00']]),
      'trips' => table(%w[id name], [[1, 'Solo'], [2, 'Crew']]),
      'catches' => table(%w[id user_id], [[1, 1]]),
      'comments' => table(%w[id body commentable_id], [[1, 'hello', 1], [2, 'orphan', 9999]]),
      'user_spots' => table(%w[id spot_id user_id], [[1, 1, 1], [2, 1, 1], [3, 2, 1]]),
      'spot_trips' => table(%w[spot_id trip_id], [[1, 1], [1, 1], [nil, 1], [99, 1], [2, 2]]),
      'trip_users' => table(%w[trip_id user_id], [[1, 1], [1, nil], [1, 99], [2, 1], [2, 1], [2, 2]]),
      'email_prospects' => table(%w[id email email_enrolled ios_announcement_sent_at],
                                 [[1, 'x@example.test', true, nil], [2, 'x@example.test', false, '2026-06-02T00:00:00'],
                                  [3, 'x@example.test', true, '2026-06-01T00:00:00'], [4, nil, true, nil],
                                  [5, 'y@example.test', true, nil]])
    }
  end

  # What correct migrations leave behind.
  let(:after) do
    migrated = Marshal.load(Marshal.dump(before))
    migrated['user_spots']['rows'].reject! { |row| row['id'] == 2 }
    { 1 => 'Florida', 4 => 'Texas' }.each do |id, name|
      migrated['spots']['rows'].find { |row| row['id'] == id }.merge!('state' => name,
                                                                      'updated_at' => '2026-12-12T03:04:05.678')
    end
    migrated['spot_trips'] = table(%w[spot_id trip_id], [[1, 1], [2, 2]])
    migrated['trip_users'] = table(%w[trip_id user_id], [[1, 1], [2, 1], [2, 2]])
    migrated['email_prospects'] = table(%w[id email email_enrolled ios_announcement_sent_at],
                                        [[1, 'x@example.test', false, '2026-06-01T00:00:00'],
                                         [5, 'y@example.test', true, nil]])
    add_column(migrated, 'users', 'failed_attempts', 0)
    add_column(migrated, 'users', 'locked_at', nil)
    add_column(migrated, 'users', 'email_opt_outs', [])
    add_column(migrated, 'users', 'winback_email_sent_at', nil)
    add_column(migrated, 'users', 'welcome_back_seen_at', nil)
    add_column(migrated, 'users', 'trophy_beaten_notified_at', nil)
    add_column(migrated, 'users', 'spot_patterns_seen_at', nil)
    add_column(migrated, 'users', 'trip_forecast_seen_at', nil)
    add_column(migrated, 'users', 'signup_source', nil)
    add_column(migrated, 'users', 'share_recheck_done_at', nil)
    add_column(migrated, 'users', 'season_review_seen_at', nil)
    add_column(migrated, 'users', 'my_baits_seen_at', nil)
    add_column(migrated, 'trips', 'creator_id', nil)
    add_column(migrated, 'catches', 'trophy_revoked_at', nil)
    add_column(migrated, 'catches', 'logged_via', nil)
    add_column(migrated, 'catches', 'client_uuid', nil)
    add_column(migrated, 'catches', 'sent_late', false)
    add_column(migrated, 'catches', 'caught_at_zone', nil)
    add_column(migrated, 'spots', 'want_to_try', false)
    add_column(migrated, 'user_spots', 'light_times_seen_at', nil)
    migrated['solid_queue_jobs'] = table(%w[id], [])
    migrated['deleted_catch_uuids'] = table(%w[id user_id client_uuid deleted_at], [])
    migrated
  end

  def add_column(snapshot, name, column, value)
    snapshot[name]['columns'] << column
    snapshot[name]['rows'].each { |row| row[column] = value }
  end

  # Only the general comparison: the literal checks on seed.sql's own rows and
  # its size are exercised by the workflow, against the real seed.
  def failures
    check = described_class.new(before, after)
    %i[seed_is_dirty_enough sentinels].each { |name| allow(check).to receive(name) }
    check.migrated.failures
  end

  it 'passes when exactly the documented rows are gone and the survivors carry the merged flags' do
    expect(failures).to be_empty
  end

  it 'fails when a content row is lost' do
    after['comments']['rows'].reject! { |row| row['id'] == 2 }

    expect(failures).to contain_exactly(a_string_matching(/\Acomments: 1 expected row\(s\) missing or changed, 0 /))
  end

  it 'fails when a value in a content row changes' do
    after['spots']['rows'][2]['name'] = 'Renamed'

    expect(failures).to contain_exactly(a_string_matching(/\Aspots: 1 expected row\(s\) missing or changed, 1 /))
  end

  describe 'the rewrite of legacy spot state codes' do
    def spot(id) = after['spots']['rows'].find { |row| row['id'] == id }

    def spot_failure = a_string_matching(/\Aspots: 1 expected row\(s\) missing or changed, 1 /)

    it 'fails when a legacy code is left behind' do
      spot(1).merge!('state' => 'FL', 'updated_at' => '2026-01-01T00:00:00')

      expect(failures).to contain_exactly(spot_failure)
    end

    it 'fails when a code is rewritten to the wrong state' do
      spot(4)['state'] = 'Tennessee'

      expect(failures).to contain_exactly(spot_failure)
    end

    it 'fails when a rewritten spot keeps its old updated_at (stale caches would outlive it)' do
      spot(1)['updated_at'] = '2026-01-01T00:00:00'

      expect(failures).to contain_exactly(spot_failure)
    end

    it 'fails when a spot that had no legacy code gets a new updated_at' do
      spot(3)['updated_at'] = '2026-12-12T03:04:05.678'

      expect(failures).to contain_exactly(spot_failure)
    end

    it 'fails when a two-letter value that is not a US code is changed' do
      spot(5)['state'] = 'Quebec'

      expect(failures).to contain_exactly(spot_failure)
    end

    it 'fails when anything else on a rewritten spot changes' do
      spot(1)['name'] = 'Renamed'

      expect(failures).to contain_exactly(spot_failure)
    end
  end

  it 'fails when a clean join row is deleted along with the dirty ones' do
    after['spot_trips']['rows'].reject! { |row| row['spot_id'] == 2 }

    expect(failures).to contain_exactly(a_string_matching(/\Aspot_trips: 1 expected row\(s\) missing/))
  end

  it 'fails when the newest duplicate is kept instead of the first' do
    after['user_spots'] = table(%w[id spot_id user_id], [[2, 1, 1], [3, 2, 1]])
    add_column(after, 'user_spots', 'light_times_seen_at', nil)

    expect(failures).to contain_exactly(a_string_matching(/\Auser_spots: 1 expected row\(s\) missing or changed, 1 /))
  end

  it 'fails when a dirty row is left behind' do
    after['trip_users']['rows'] << { 'trip_id' => 1, 'user_id' => 99 }

    expect(failures).to contain_exactly(a_string_matching(/\Atrip_users: 0 expected row\(s\) missing or changed, 1 /))
  end

  it 'fails when a duplicate join row survives' do
    after['trip_users']['rows'] << { 'trip_id' => 2, 'user_id' => 1 }

    expect(failures).to contain_exactly(a_string_matching(/\Atrip_users: .* 1 unexpected/))
  end

  it 'fails when an unsubscribe is lost in the prospect merge' do
    after['email_prospects']['rows'].first['email_enrolled'] = true

    expect(failures).to contain_exactly(a_string_matching(/\Aemail_prospects: 1 expected row\(s\) missing or changed/))
  end

  it 'fails when a table or a column disappears' do
    after.delete('catches')
    after['users']['columns'].delete('email')
    after['users']['rows'].each { |row| row.delete('email') }

    expect(failures).to include(a_string_matching(/\Acatches: table is gone/),
                                a_string_matching(/\Ausers: column\(s\) email are gone/))
  end

  # S2F-074 drops trip_emails once no code reads it (I-043, Scott approved
  # deleting its rows 2026-12-17). That one table may be gone; no other may.
  describe 'the documented drop of trip_emails' do
    before do
      before['trip_emails'] = table(%w[id trip_id email], [[1, 1, 'c@example.test'], [2, 2, 'd@example.test']])
      after['trip_emails'] = Marshal.load(Marshal.dump(before['trip_emails']))
    end

    it 'accepts trip_emails dropped by the migrations' do
      after.delete('trip_emails')

      expect(failures).to be_empty
    end

    it "still requires trip_emails' rows unchanged when it is kept" do
      expect(failures).to be_empty

      after['trip_emails']['rows'].first['email'] = 'changed@example.test'

      expect(failures)
        .to contain_exactly(a_string_matching(/\Atrip_emails: 1 expected row\(s\) missing or changed, 1 /))
    end

    it 'still requires trip_emails to keep its columns when it is kept' do
      after['trip_emails']['columns'].delete('email')
      after['trip_emails']['rows'].each { |row| row.delete('email') }

      expect(failures).to include(a_string_matching(/\Atrip_emails: column\(s\) email are gone/))
    end

    it 'fails any other table that is gone' do
      after.delete('trip_emails')
      after.delete('trips')

      expect(failures).to include(a_string_matching(/\Atrips: table is gone/))
      expect(failures).not_to include(a_string_matching(/\Atrip_emails/))
    end

    # The seed's trip_emails rows are counted where they are: after the
    # migrations while the table is kept, before them once it is dropped (so
    # the drop still runs over real rows).
    def row_count_failures
      check = described_class.new(before, after)
      check.send(:sentinels)
      check.failures.grep(/\Atrip_emails row count/)
    end

    it 'counts the seeded trip_emails rows before the migrations once the table is dropped' do
      stub_const("#{described_class}::CONTENT_COUNTS", { 'trip_emails' => 2 })
      after.delete('trip_emails')
      expect(row_count_failures).to be_empty

      before['trip_emails']['rows'].pop
      expect(row_count_failures).to contain_exactly('trip_emails row count: expected 2, got 1')
    end

    it 'counts the trip_emails rows after the migrations while the table is kept' do
      stub_const("#{described_class}::CONTENT_COUNTS", { 'trip_emails' => 2 })
      expect(row_count_failures).to be_empty

      after['trip_emails']['rows'].pop
      expect(row_count_failures).to contain_exactly('trip_emails row count: expected 2, got 1')
    end
  end

  # QA (S2F-073): skipping a dropped trip_emails must not hide anything else.
  describe 'the edges of the trip_emails exemption' do
    before do
      before['trip_emails'] = table(%w[id trip_id email], [[1, 1, 'c@example.test']])
      after['trip_emails'] = Marshal.load(Marshal.dump(before['trip_emails']))
    end

    it 'still reports a changed row in another table when trip_emails is dropped' do
      after.delete('trip_emails')
      after['trips']['rows'].first['name'] = 'Renamed'

      expect(failures).to contain_exactly(a_string_matching(/\Atrips: 1 expected row\(s\) missing or changed/))
    end

    it 'fails a trip_emails that is still in the AFTER snapshot but empty (rows deleted, table kept)' do
      after['trip_emails']['rows'].clear

      expect(failures).to contain_exactly(a_string_matching(/\Atrip_emails: 1 expected row\(s\) missing or changed/))
    end

    it 'still requires seeded trip_emails rows before the migrations when the table is dropped' do
      stub_const("#{described_class}::MINIMUM_REMOVED", {})
      stub_const("#{described_class}::MINIMUM_REWRITTEN_SPOTS", -1)
      stub_const("#{described_class}::CONTENT", %w[trip_emails])
      after.delete('trip_emails')
      check = described_class.new(before, after)
      check.send(:seed_is_dirty_enough, before.transform_values { |data| data['rows'] })
      expect(check.failures).to be_empty

      before['trip_emails']['rows'].clear
      check = described_class.new(before, after)

      check.send(:seed_is_dirty_enough, before.transform_values { |data| data['rows'] })

      expect(check.failures).to include('trip_emails: seed.sql holds no rows, so their survival was not tested')
    end

    it 'does not let trip_emails vanish between the migrated database and a re-run (#unchanged)' do
      gone = Marshal.load(Marshal.dump(after))
      gone.delete('trip_emails')

      expect(described_class.new(after, gone).unchanged.failures)
        .to contain_exactly('trip_emails: table exists in only one snapshot')
      expect(described_class.new(gone, Marshal.load(Marshal.dump(gone))).unchanged.failures).to be_empty
    end

    it 'does not let trip_emails vanish across the throttle-log prune (#pruned)' do
      logs = table(%w[id path], [[4, '/ai/chat'], [5, '/ai/chat'], [6, nil], [7, '/ai/chat']])
      kept = table(%w[id path], [[7, '/ai/chat']])

      failures = described_class.new({ 'throttle_logs' => logs, 'trip_emails' => before['trip_emails'] },
                                     { 'throttle_logs' => kept }).pruned.failures

      expect(failures).to contain_exactly('trip_emails: table exists in only one snapshot')
    end
  end

  it 'fails when a new column is not at its default on existing rows' do
    after['users']['rows'].first['failed_attempts'] = 3

    expect(failures).to contain_exactly('users.failed_attempts: 1 existing row(s) are not 0')
  end

  it 'fails when an existing member starts out opted out of an email type' do
    after['users']['rows'].first['email_opt_outs'] = ['winback']

    expect(failures).to contain_exactly('users.email_opt_outs: 1 existing row(s) are not []')
  end

  it 'fails on a column or table it has not been taught about' do
    add_column(after, 'spots', 'surprise', nil)
    after['mystery'] = table(%w[id], [])

    expect(failures).to contain_exactly(a_string_matching(/\Aspots: unexpected new column\(s\) surprise/),
                                        a_string_matching(/\Amystery: unexpected new table/))
  end

  it 'fails when a new table already holds rows' do
    after['solid_queue_jobs'] = table(%w[id], [[1]])

    expect(failures).to contain_exactly('solid_queue_jobs: a new table is not empty after the migrations')
  end

  it 'fails when the remembered catch uuids do not start out empty (S2F-205)' do
    after['deleted_catch_uuids']['rows'] << { 'id' => 1 }

    expect(failures).to contain_exactly('deleted_catch_uuids: a new table is not empty after the migrations')
  end

  describe '#unchanged' do
    it 'passes for identical snapshots and fails on any difference' do
      expect(described_class.new(after, Marshal.load(Marshal.dump(after))).unchanged.failures).to be_empty

      changed = Marshal.load(Marshal.dump(after))
      changed['trips']['rows'].first['creator_id'] = 1
      failures = described_class.new(after, changed).unchanged.failures
      expect(failures).to contain_exactly(a_string_matching(/\Atrips: 1 expected/))
    end
  end

  describe '#pruned' do
    let(:logs) { table(%w[id path], [[3, '/ai/chat'], [4, '/ai/chat'], [5, '/ai/chat'], [6, nil], [7, '/ai/chat']]) }
    let(:kept) { table(%w[id path], [[3, '/ai/chat'], [7, '/ai/chat']]) }

    it 'allows exactly the expired throttle logs to go' do
      expect(described_class.new({ 'throttle_logs' => logs }, { 'throttle_logs' => kept }).pruned.failures).to be_empty
    end

    it 'fails when a recent log is pruned too, or an expired one is kept' do
      too_many = table(%w[id path], [[7, '/ai/chat']])
      too_few = table(%w[id path], [[3, '/ai/chat'], [4, '/ai/chat'], [7, '/ai/chat']])

      expect(described_class.new({ 'throttle_logs' => logs },
                                 { 'throttle_logs' => too_many }).pruned.failures).not_to be_empty
      expect(described_class.new({ 'throttle_logs' => logs },
                                 { 'throttle_logs' => too_few }).pruned.failures).not_to be_empty
    end
  end
end
