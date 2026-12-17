# frozen_string_literal: true

require 'spec_helper'
require 'json'
require_relative '../../script/upgrade_path/sql_audit'

# bin/ci-upgrade-path reads the SQL the pending migrations really ran and fails
# on anything unsafe against a live table. These examples are its negative
# controls: each unsafe statement, written the way Active Record logs it, must
# be caught, and the safe forms the real migrations use must pass.
RSpec.describe UpgradePath::SqlAudit do
  def log_for(*statements)
    body = statements.map { |sql| "  \e[1m\e[35m (0.4ms)\e[0m  \e[1m\e[35m#{sql}\e[0m" }
    ['== 20270101000000 ChangeThings: migrating ===', *body,
     '== 20270101000000 ChangeThings: migrated (0.01s) ==='].join("\n")
  end

  def audit(*statements, live: %w[users trips spots spot_trips email_prospects])
    described_class.new(log_for(*statements), live).run
  end

  def unsafe(*statements) = audit(*statements).migrations.first.unsafe

  it 'reads the live tables out of a schema file' do
    schema = %(  create_table "users", force: :cascade do |t|\n  end\n  create_table "spot_trips", id: false do |t|\n)
    expect(described_class.live_tables(schema)).to eq(%w[users spot_trips])
  end

  it 'reads the same statements out of a JSON production log' do
    sql = 'CREATE INDEX "index_users_on_created_at" ON "users" ("created_at")'
    line = JSON.generate(time: '2026-12-12T00:00:00.000Z', level: 'DEBUG', env: 'production',
                         message: "  \e[1m\e[35m (0.4ms)\e[0m  \e[1m\e[35m#{sql}\e[0m")
    log = ['== 20270101000000 ChangeThings: migrating ===', line,
           '== 20270101000000 ChangeThings: migrated (0.01s) ==='].join("\n")

    migration = described_class.new(log, %w[users]).run.migrations.first

    expect(migration.statements.size).to eq(1)
    expect(migration.unsafe).to contain_exactly(a_string_matching(/without CONCURRENTLY/))
  end

  describe 'unsafe statements on a live table' do
    {
      'an index built without CONCURRENTLY' =>
        ['CREATE INDEX "index_users_on_created_at" ON "users" ("created_at")', /without CONCURRENTLY/],
      'an index dropped without CONCURRENTLY' =>
        ['DROP INDEX "index_users_on_email"', /dropped without CONCURRENTLY/],
      'a foreign key added with a validating scan' =>
        ['ALTER TABLE "trips" ADD CONSTRAINT "fk_rails_1" FOREIGN KEY ("creator_id") REFERENCES "users" ("id")',
         /foreign key added without NOT VALID/],
      'a check constraint added with a validating scan' =>
        ['ALTER TABLE "spot_trips" ADD CONSTRAINT spot_id_not_null CHECK (spot_id IS NOT NULL)',
         /check added without NOT VALID/],
      'SET NOT NULL with no validated check first' =>
        ['ALTER TABLE "spot_trips" ALTER COLUMN "spot_id" SET NOT NULL', /SET NOT NULL/],
      'a NOT NULL column with no default' =>
        ['ALTER TABLE "users" ADD "failed_attempts" integer NOT NULL', /without a default/],
      'a column with a computed default' =>
        ['ALTER TABLE "users" ADD "token" uuid DEFAULT gen_random_uuid() NOT NULL', /computed default/],
      'a column type change' =>
        ['ALTER TABLE "users" ALTER COLUMN "bio" TYPE character varying', /type changed/],
      'a dropped column' => ['ALTER TABLE "users" DROP COLUMN "bio"', /column dropped/],
      'a renamed column' => ['ALTER TABLE "users" RENAME COLUMN "bio" TO "about"', /rename/],
      'a unique constraint added directly' =>
        ['ALTER TABLE "users" ADD CONSTRAINT one_email UNIQUE ("email")', /unique constraint added directly/],
      'a dropped table' => ['DROP TABLE "trips"', /drop table/],
      'a truncate' => ['TRUNCATE "trips"', /truncate/],
      'a delete from a table no migration is documented to clean' =>
        ['DELETE FROM users WHERE confirmed_at IS NULL', /writes to live table users/],
      'an update of user content' => ["UPDATE \"trips\" SET \"name\" = 'x'", /writes to live table trips/],
      'a rewrite of spot states with no batch limit' =>
        ["UPDATE spots SET state = names.name, updated_at = NOW() FROM (VALUES ('FL', 'Florida')) AS names " \
         '(code, name) WHERE UPPER(spots.state) = names.code', /unbatched rewrite of spots/],
      'a rewrite of a spot column no migration is documented to change' =>
        ["UPDATE spots SET state = 'Florida', lat = 0 WHERE spots.id = ANY (ARRAY(SELECT id FROM spots LIMIT 1000))",
         /rewrites spots column\(s\) no migration is documented to change \(lat\)/],
      'a delete from the table whose states are rewritten' =>
        ['DELETE FROM spots WHERE id = ANY (ARRAY(SELECT id FROM spots LIMIT 1000))',
         /writes to live table spots other than the documented UPDATE/],
      'a clean-up delete with no batch limit' =>
        ['DELETE FROM spot_trips WHERE spot_id IS NULL', /unbatched clean-up of spot_trips/],
      'a merge of a table no migration is documented to clean' =>
        ['WITH dupes AS (SELECT MIN(id) AS keep FROM users GROUP BY email LIMIT 5000) ' \
         'DELETE FROM users USING dupes WHERE id <> keep', /writes to live table users/]
    }.each do |what, (sql, message)|
      it "catches #{what}" do
        expect(unsafe(sql)).to contain_exactly(a_string_matching(message))
      end
    end

    it 'catches a constraint validated inside the transaction that added it' do
      add = 'ALTER TABLE "trips" ADD CONSTRAINT "fk_1" FOREIGN KEY ("creator_id") REFERENCES "users" ("id") NOT VALID'
      validate = 'ALTER TABLE "trips" VALIDATE CONSTRAINT "fk_1"'
      in_one_transaction = unsafe('BEGIN', add, validate, 'COMMIT')

      expect(in_one_transaction).to contain_exactly(a_string_matching(/inside the transaction that added it/))
      expect(unsafe(add, validate)).to be_empty
    end
  end

  describe 'the safe forms the migrations use' do
    it 'passes concurrent index builds and drops' do
      expect(unsafe('CREATE UNIQUE INDEX CONCURRENTLY IF NOT EXISTS "index_users_on_x" ON "users" ("x")',
                    'DROP INDEX CONCURRENTLY IF EXISTS "index_email_prospects_on_email"')).to be_empty
    end

    it 'passes NOT NULL enforced through a validated check, with batched clean-up' do
      expect(unsafe("SET lock_timeout = '5s'",
                    'ALTER TABLE "spot_trips" ADD CONSTRAINT spot_id_not_null CHECK (spot_id IS NOT NULL) NOT VALID',
                    'RESET lock_timeout',
                    'DELETE FROM spot_trips WHERE ctid = ANY (ARRAY(' \
                    'SELECT ctid FROM spot_trips WHERE spot_id IS NULL LIMIT 5000))',
                    'ALTER TABLE "spot_trips" VALIDATE CONSTRAINT "spot_id_not_null"',
                    'ALTER TABLE "spot_trips" ALTER COLUMN "spot_id" SET NOT NULL',
                    'ALTER TABLE "spot_trips" DROP CONSTRAINT "spot_id_not_null"')).to be_empty
    end

    it 'passes the batched rewrite of legacy spot state codes' do
      expect(unsafe("UPDATE spots SET state = names.name, updated_at = NOW() FROM (VALUES ('FL', 'Florida')) " \
                    'AS names (code, name) WHERE spots.id = ANY (ARRAY(SELECT id FROM spots WHERE ' \
                    "UPPER(spots.state) IN ('FL') ORDER BY id LIMIT 1000)) AND UPPER(spots.state) = names.code"))
        .to be_empty
    end

    it 'passes a nullable column and a NOT NULL column with a constant default' do
      expect(unsafe('ALTER TABLE "users" ADD "locked_at" timestamp(6)',
                    'ALTER TABLE "users" ADD "failed_attempts" integer DEFAULT 0 NOT NULL')).to be_empty
    end

    it 'ignores tables the release itself creates, and Rails bookkeeping' do
      expect(unsafe('CREATE TABLE "solid_queue_jobs" ("id" bigserial primary key)',
                    'CREATE INDEX "index_solid_queue_jobs_on_x" ON "solid_queue_jobs" ("x")',
                    'ALTER TABLE "solid_queue_jobs" ADD CONSTRAINT "fk_2" FOREIGN KEY ("x") REFERENCES "users" ("id")',
                    %q(INSERT INTO "schema_migrations" ("version") VALUES ('20270101000000')))).to be_empty
    end
  end

  describe 'lock_timeout notes' do
    let(:add_column) { 'ALTER TABLE "users" ADD "locked_at" timestamp(6)' }

    it 'notes a brief exclusive lock taken with no lock_timeout, which fails the check' do
      result = audit(add_column)

      expect(result.migrations.first.notes).to contain_exactly(a_string_matching(/no lock_timeout/))
      expect(result).to be_unguarded_locks
      expect(result).not_to be_unsafe
    end

    it 'has nothing to note under SET LOCAL lock_timeout until the transaction ends' do
      result = audit('BEGIN', "SET LOCAL lock_timeout = '10s'", add_column, 'COMMIT',
                     add_column.sub('locked_at', 'other'))

      expect(result.migrations.first.notes).to contain_exactly(a_string_matching(/ADD other/))
    end

    it 'has nothing to note between SET and RESET lock_timeout' do
      result = audit("SET lock_timeout = '5s'", add_column, 'RESET lock_timeout')

      expect(result.migrations.first.notes).to be_empty
      expect(result).not_to be_unguarded_locks
    end
  end

  # S2F-074 drops trip_emails once no code reads it (I-043). That one named
  # drop is allowed, and only under a lock_timeout; every other drop is not.
  describe 'the documented drop of trip_emails' do
    let(:live) { %w[users trips trip_emails] }
    let(:drops) { ['DROP TABLE "trip_emails"', 'DROP TABLE IF EXISTS "trip_emails"'] }

    it 'allows the documented drop of trip_emails under a lock_timeout' do
      drops.each do |drop|
        result = audit("SET lock_timeout = '5s'", drop, 'RESET lock_timeout', live:)

        expect(result.migrations.first.unsafe).to be_empty
        expect(result.migrations.first.notes).to be_empty
        expect(result).not_to be_unguarded_locks
      end
    end

    it 'notes the documented drop when it runs with no lock_timeout' do
      drops.each do |drop|
        result = audit(drop, live:)

        expect(result.migrations.first.unsafe).to be_empty
        expect(result.migrations.first.notes)
          .to contain_exactly(a_string_matching(/brief exclusive lock on trip_emails taken with no lock_timeout/))
        expect(result).to be_unguarded_locks
      end
    end

    it 'still calls a drop of any other table unsafe' do
      result = audit("SET lock_timeout = '5s'", 'DROP TABLE "trips"', 'DROP TABLE IF EXISTS "users"',
                     'TRUNCATE "trip_emails"', 'LOCK TABLE "trip_emails"', 'RESET lock_timeout', live:)

      expect(result.migrations.first.unsafe).to contain_exactly(
        a_string_matching(/\Adrop table on a live table: DROP TABLE trips/),
        a_string_matching(/\Adrop table on a live table: DROP TABLE IF EXISTS users/),
        a_string_matching(/\Atruncate on a live table/), a_string_matching(/\Alock table on a live table/)
      )
    end
  end

  # QA (S2F-073): the exemption is exactly one statement shape on one table.
  describe 'the edges of the trip_emails exemption' do
    let(:live) { %w[users trips trip_emails trip_emails_archive] }

    def guarded(*statements) = audit("SET lock_timeout = '5s'", *statements, 'RESET lock_timeout', live:)

    it 'still calls a CASCADE drop of trip_emails unsafe (it would take dependent objects with it)' do
      expect(guarded('DROP TABLE "trip_emails" CASCADE').migrations.first.unsafe)
        .to contain_exactly(a_string_matching(/\Adrop table on a live table: DROP TABLE trip_emails CASCADE/))
    end

    it 'still calls a multi-table drop that names trip_emails unsafe' do
      expect(guarded('DROP TABLE "trip_emails", "users"').migrations.first.unsafe)
        .to contain_exactly(a_string_matching(/\Adrop table on a live table: DROP TABLE trip_emails, users/))
    end

    it 'still calls a drop of a table whose name only starts with trip_emails unsafe' do
      expect(guarded('DROP TABLE "trip_emails_archive"').migrations.first.unsafe)
        .to contain_exactly(a_string_matching(/\Adrop table on a live table: DROP TABLE trip_emails_archive/))
    end

    it 'allows the drop under SET LOCAL lock_timeout, and notes it again once the transaction ends' do
      result = audit('BEGIN', "SET LOCAL lock_timeout = '10s'", 'DROP TABLE "trip_emails"', 'COMMIT',
                     'DROP TABLE IF EXISTS "trip_emails"', live:)

      expect(result.migrations.first.unsafe).to be_empty
      expect(result.migrations.first.notes)
        .to contain_exactly(a_string_matching(/no lock_timeout: DROP TABLE IF EXISTS trip_emails\z/))
      expect(result).to be_unguarded_locks
    end

    it "notes the drop when lock_timeout was switched off with SET lock_timeout = '0'" do
      result = audit("SET lock_timeout = '0'", 'DROP TABLE "trip_emails"', live:)

      expect(result.migrations.first.notes).to contain_exactly(a_string_matching(/brief exclusive lock on trip_emails/))
      expect(result).to be_unguarded_locks
    end

    it 'reads the guarded drop out of a JSON production log the same way' do
      lines = ["SET lock_timeout = '5s'", 'DROP TABLE "trip_emails"', 'RESET lock_timeout'].map do |sql|
        JSON.generate(time: '2026-12-12T00:00:00.000Z', level: 'DEBUG', env: 'production',
                      message: "  \e[1m\e[35m (0.4ms)\e[0m  \e[1m\e[35m#{sql}\e[0m")
      end
      log = ['== 20270101000000 DropTripEmails: migrating ===', *lines,
             '== 20270101000000 DropTripEmails: migrated (0.01s) ==='].join("\n")

      migration = described_class.new(log, live).run.migrations.first

      expect(migration.statements.map(&:sql)).to eq(['DROP TABLE trip_emails'])
      expect(migration.unsafe).to be_empty
      expect(migration.notes).to be_empty
    end
  end

  it 'reports each migration with its verdict' do
    report = audit('CREATE INDEX "index_users_on_created_at" ON "users" ("created_at")').report

    expect(report).to include('UNSAFE 20270101000000 ChangeThings (1 statements)')
      .and include('index built without CONCURRENTLY')
  end
end
