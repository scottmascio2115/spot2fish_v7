# frozen_string_literal: true

require 'rails_helper'
require 'rake'

RSpec.describe 'db_integrity:preflight rake task' do
  before(:all) do
    Rails.application.load_tasks if Rake::Task.tasks.empty?
  end

  let(:task) { Rake::Task['db_integrity:preflight'] }
  let(:connection) { ActiveRecord::Base.connection }
  let(:user) { create(:user) }
  let(:spot) { create(:spot) }
  let(:trip) { create(:trip) }

  # The preflight exists for a database that does NOT have the constraints yet
  # (production, before the migrations). The test schema already has them, and
  # they would reject every violation planted below — so each example first
  # strips them inside its own transaction (Postgres DDL is transactional; the
  # rollback at the end of the example puts them back).
  before do
    DbIntegrity::Preflight::FOREIGN_KEYS.each do |child, _column, parent|
      connection.remove_foreign_key(child, parent, if_exists: true)
    end
    DbIntegrity::Preflight::UNIQUE.each do |table, columns|
      connection.indexes(table).select { |index| index.unique && index.columns == columns }
                .each { |index| connection.remove_index(table, name: index.name) }
    end
    DbIntegrity::Preflight::NOT_NULL.each do |table, column|
      connection.change_column_null(table, column, true)
    end
    task.reenable
  end

  # Raw SQL throughout: model validations (and the constraints themselves, once
  # present) exist precisely to stop these rows being written.
  def insert(table, attrs)
    stamps = connection.column_exists?(table, :created_at) ? { created_at: Time.current, updated_at: Time.current } : {}
    row = attrs.merge(stamps)
    connection.execute(
      ApplicationRecord.sanitize_sql(
        ["INSERT INTO #{table} (#{row.keys.join(', ')}) VALUES (#{row.keys.map { '?' }.join(', ')})", *row.values]
      )
    )
  end

  def violations
    DbIntegrity::Preflight.new.run.results.to_h { |result| [result.check.label, result.violations] }
  end

  def run_task
    task.invoke
  end

  context 'when the data is clean' do
    before do
      insert('user_spots', user_id: user.id, spot_id: spot.id)
      insert('spot_trips', trip_id: trip.id, spot_id: spot.id)
      insert('trip_users', trip_id: trip.id, user_id: user.id)
      create(:trip_email, trip: trip)
      create(:email_prospect)
    end

    it 'reports every check as passing and exits zero' do
      expect { run_task }.to output(/All 14 checks passed/).to_stdout
    end

    it 'prints the row counts of the tables it would constrain' do
      expect { run_task }.to output(/Table rows: .*spot_trips=1 .*trip_users=1/).to_stdout
    end

    it 'has no failures' do
      expect(violations.values).to all(be_zero)
    end
  end

  context 'with duplicates that would break a unique index' do
    it 'counts the surplus rows of each duplicated pair' do
      3.times { insert('user_spots', user_id: user.id, spot_id: spot.id) }
      2.times { insert('spot_trips', trip_id: trip.id, spot_id: spot.id) }
      2.times { insert('trip_users', trip_id: trip.id, user_id: user.id) }
      2.times { insert('email_prospects', email: 'twice@example.com') }

      expect(violations).to include(
        'user_spots (user_id, spot_id)' => 2,
        'spot_trips (trip_id, spot_id)' => 1,
        'trip_users (trip_id, user_id)' => 1,
        'email_prospects (email)' => 1
      )
    end
  end

  context 'with orphans that would break a foreign key' do
    it 'counts join rows pointing at a missing spot, trip or user' do
      missing = 2_000_000_000
      insert('spot_trips', trip_id: trip.id, spot_id: missing)
      insert('spot_trips', trip_id: missing, spot_id: spot.id)
      insert('trip_users', trip_id: missing, user_id: user.id)
      2.times { |i| insert('trip_users', trip_id: trip.id, user_id: missing + i) }

      expect(violations).to include(
        'spot_trips.spot_id -> spots.id' => 1,
        'spot_trips.trip_id -> trips.id' => 1,
        'trip_users.trip_id -> trips.id' => 1,
        'trip_users.user_id -> users.id' => 2
      )
    end
  end

  context 'with NULLs that would break a NOT NULL' do
    it 'counts the NULL rows per column, without miscounting them as duplicates or orphans' do
      2.times { insert('spot_trips', trip_id: trip.id, spot_id: nil) }
      insert('spot_trips', trip_id: nil, spot_id: spot.id)
      insert('trip_users', trip_id: nil, user_id: user.id)
      insert('trip_users', trip_id: trip.id, user_id: nil)
      insert('trip_emails', email: 'nobody@example.com', trip_id: nil)
      2.times { insert('email_prospects', email: nil) }

      expect(violations).to eq(
        'user_spots (user_id, spot_id)' => 0, 'spot_trips (trip_id, spot_id)' => 0,
        'trip_users (trip_id, user_id)' => 0, 'email_prospects (email)' => 0,
        'spot_trips.spot_id -> spots.id' => 0, 'spot_trips.trip_id -> trips.id' => 0,
        'trip_users.trip_id -> trips.id' => 0, 'trip_users.user_id -> users.id' => 0,
        'spot_trips.spot_id' => 2, 'spot_trips.trip_id' => 1,
        'trip_users.trip_id' => 1, 'trip_users.user_id' => 1,
        'trip_emails.trip_id' => 1, 'email_prospects.email' => 2
      )
    end
  end

  context 'when violations exist' do
    before do
      2.times { insert('user_spots', user_id: user.id, spot_id: spot.id) }
      insert('trip_emails', email: 'nobody@example.com', trip_id: nil)
    end

    it 'names each failing constraint with its count and a query to inspect the rows' do
      expected = a_string_matching(/\[FAIL\] unique\s+user_spots \(user_id, spot_id\)\s+1 violating row/)
                 .and(a_string_matching(/\[FAIL\] not_null\s+trip_emails\.trip_id\s+1 violating row/))
                 .and(a_string_matching(/inspect: SELECT \* FROM trip_emails WHERE trip_id IS NULL;/))
                 .and(a_string_matching(/2 of 14 checks FAILED/))

      expect { run_task }.to raise_error(SystemExit).and output(expected).to_stdout
    end

    it 'exits non-zero' do
      expect { run_task }.to raise_error(SystemExit) { |error| expect(error.status).to eq(1) }
                         .and output.to_stdout
    end

    it 'changes nothing' do
      counts = lambda do
        %w[user_spots trip_emails].map { |table| connection.select_value("SELECT COUNT(*) FROM #{table}") }
      end
      before = counts.call

      expect { run_task }.to raise_error(SystemExit).and output.to_stdout
      expect(counts.call).to eq(before)
    end
  end

  it 'runs read-only: a query that tries to write is refused by the database' do
    create(:email_prospect)
    deleting = DbIntegrity::Preflight::Check.new(:unique, 'sabotage', 'DELETE FROM email_prospects', '')
    allow(DbIntegrity::Preflight).to receive(:checks).and_return([deleting])

    expect { DbIntegrity::Preflight.new.run }.to raise_error(ActiveRecord::StatementInvalid, /read-only transaction/)
    expect(EmailProspect.count).to eq(1)
  end
end
