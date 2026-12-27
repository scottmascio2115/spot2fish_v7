# frozen_string_literal: true

require 'rails_helper'

# DbIntegrity::SafeConstraints deletes production rows during a release (NULLs,
# orphans, duplicates) and then adds the constraint that forbids them. The
# migration specs reach it only through particular migrations; this spec pins
# each helper on its own.
#
# Isolation as in spec/migrations/join_table_constraints_spec.rb: the helpers
# build indexes concurrently, which Postgres refuses inside a transaction, so
# the examples run without the usual transaction wrapper. They never touch the
# app's tables instead: every table is created with raw SQL in a throwaway
# Postgres schema that the connection's search_path points at, and the schema
# is dropped after each example.
module SafeConstraintsSpec
  SCRATCH = 'safe_constraints_spec'

  # A bare migration with the module mixed in, the way the constraint
  # migrations use it.
  class Harness < ActiveRecord::Migration[8.0]
    include DbIntegrity::SafeConstraints

    disable_ddl_transaction!
  end
end

RSpec.describe DbIntegrity::SafeConstraints, :without_transaction do
  self.use_transactional_tests = false

  let(:scratch) { SafeConstraintsSpec::SCRATCH }
  let(:connection) { ActiveRecord::Base.lease_connection }
  let(:logged) { [] }
  # Everything the helpers `say` lands in `logged` instead of on stdout.
  let(:migration) do
    SafeConstraintsSpec::Harness.new.tap do |harness|
      lines = logged
      harness.define_singleton_method(:say) { |message, _subitem = false| lines << message }
    end
  end

  # The rest of the suite runs in this database afterwards: fail loudly if an
  # example left the scratch schema behind, the connection pointed at it, or
  # moved the session's lock_timeout away from its default.
  after(:all) do
    connection = ActiveRecord::Base.lease_connection
    scratch = SafeConstraintsSpec::SCRATCH
    leftovers = [
      connection.select_value("SELECT nspname FROM pg_namespace WHERE nspname = '#{scratch}'"),
      connection.select_value('SHOW search_path')[scratch],
      connection.select_value("SELECT 'lock_timeout changed' FROM pg_settings " \
                              "WHERE name = 'lock_timeout' AND setting <> reset_val")
    ].compact
    raise "safe constraints spec did not restore the database: #{leftovers.inspect}" if leftovers.any?
  end

  around do |example|
    original_path = connection.schema_search_path
    connection.execute("DROP SCHEMA IF EXISTS #{scratch} CASCADE")
    connection.execute("CREATE SCHEMA #{scratch}")
    connection.schema_search_path = scratch
    # A helper that waits for a lock for ever would hang the suite: fail instead.
    connection.execute("SET statement_timeout = '15s'")
    # Start each example from the session default, so a leak fails the example that caused it.
    connection.execute('RESET lock_timeout')
    lock_timeout_before = connection.select_value('SHOW lock_timeout')
    example.run
    # Every helper resets lock_timeout; one that leaves it set fails the example that ran it.
    lock_timeout_after = connection.select_value('SHOW lock_timeout')
    if lock_timeout_after != lock_timeout_before
      raise "lock_timeout left at #{lock_timeout_after.inspect} (was #{lock_timeout_before.inspect})"
    end
  ensure
    connection.execute('RESET statement_timeout')
    connection.schema_search_path = original_path
    connection.execute("DROP SCHEMA IF EXISTS #{scratch} CASCADE")
    connection.schema_cache.clear!
  end

  def ids(table)
    connection.select_values("SELECT id FROM #{table} ORDER BY id")
  end

  def column_not_null?(table, column)
    connection.select_value(<<~SQL.squish)
      SELECT attnotnull FROM pg_attribute
      WHERE attrelid = to_regclass('#{table}') AND attname = '#{column}' AND NOT attisdropped
    SQL
  end

  # [type, name, validated?] for every foreign key and check constraint.
  def constraints(table)
    connection.select_rows(<<~SQL.squish)
      SELECT contype, conname, convalidated FROM pg_constraint
      WHERE conrelid = to_regclass('#{table}') AND contype IN ('f', 'c') ORDER BY 2
    SQL
  end

  # [name, unique?, valid?, definition] for every non-primary index on the table.
  def indexes(table)
    connection.select_rows(<<~SQL.squish)
      SELECT c.relname, i.indisunique, i.indisvalid AND i.indisready, pg_get_indexdef(i.indexrelid)
      FROM pg_index i JOIN pg_class c ON c.oid = i.indexrelid
      WHERE i.indrelid = to_regclass('#{table}') AND NOT i.indisprimary ORDER BY 1
    SQL
  end

  def lock_timeout
    connection.select_value('SHOW lock_timeout')
  end

  # A unique index built concurrently over duplicates fails and leaves an
  # INVALID index behind, exactly as an interrupted release would.
  def leave_invalid_unique_index(table, columns, name)
    expect do
      connection.execute("CREATE UNIQUE INDEX CONCURRENTLY #{name} ON #{table} (#{columns})")
    end.to raise_error(ActiveRecord::RecordNotUnique)
    expect(indexes(table)).to include([name, true, false, a_string_including(name)])
  end

  describe '#enforce_not_null' do
    before do
      connection.execute('CREATE TABLE nn_items (id bigserial PRIMARY KEY, label integer)')
      connection.execute('INSERT INTO nn_items (id, label) VALUES (1, 41), (2, NULL), (3, 43), (4, NULL)')
    end

    it 'enforce_not_null deletes NULL rows, sets NOT NULL, drops its check and is re-runnable' do
      migration.enforce_not_null('nn_items', 'label', key: 'id')

      expect(ids('nn_items')).to eq([1, 3])
      expect(column_not_null?('nn_items', 'label')).to be(true)
      expect(constraints('nn_items')).to eq([])
      expect(logged).to include('nn_items: removed 2 row(s) with a NULL label')

      logged.clear
      expect { migration.enforce_not_null('nn_items', 'label', key: 'id') }.not_to raise_error
      expect(ids('nn_items')).to eq([1, 3])
      expect(column_not_null?('nn_items', 'label')).to be(true)
      expect(constraints('nn_items')).to eq([])
      expect(logged).to eq([])
    end

    it 'finishes the job after a run that stopped once the NOT VALID check was added' do
      connection.execute(
        'ALTER TABLE nn_items ADD CONSTRAINT nn_items_label_not_null CHECK (label IS NOT NULL) NOT VALID'
      )
      expect(constraints('nn_items')).to eq([['c', 'nn_items_label_not_null', false]])

      migration.enforce_not_null('nn_items', 'label', key: 'id')

      expect(ids('nn_items')).to eq([1, 3])
      expect(column_not_null?('nn_items', 'label')).to be(true)
      expect(constraints('nn_items')).to eq([])
      expect(logged.grep(/add_check_constraint/)).to eq([])
    end

    it 'drops the leftover check after a run that stopped once the column was NOT NULL' do
      connection.execute('DELETE FROM nn_items WHERE label IS NULL')
      connection.execute('ALTER TABLE nn_items ADD CONSTRAINT nn_items_label_not_null CHECK (label IS NOT NULL)')
      connection.execute('ALTER TABLE nn_items ALTER COLUMN label SET NOT NULL')

      migration.enforce_not_null('nn_items', 'label', key: 'id')

      expect(ids('nn_items')).to eq([1, 3])
      expect(column_not_null?('nn_items', 'label')).to be(true)
      expect(constraints('nn_items')).to eq([])
    end

    it 'deletes NULL rows by ctid when no key is given' do
      migration.enforce_not_null('nn_items', 'label')

      expect(ids('nn_items')).to eq([1, 3])
      expect(column_not_null?('nn_items', 'label')).to be(true)
    end
  end

  describe '#enforce_foreign_key' do
    before do
      connection.execute('CREATE TABLE fk_parents (id bigserial PRIMARY KEY)')
      connection.execute('CREATE TABLE fk_children (id bigserial PRIMARY KEY, parent_id bigint)')
      connection.execute('INSERT INTO fk_parents (id) VALUES (1), (2)')
      # 1, 2: valid parents; 3: NULL key; 4, 5: point at parents that do not exist.
      connection.execute(
        'INSERT INTO fk_children (id, parent_id) VALUES (1, 1), (2, 2), (3, NULL), (4, 900), (5, 901)'
      )
    end

    it 'enforce_foreign_key deletes orphans only, keeps NULLs, validates the key' do
      migration.enforce_foreign_key('fk_children', 'fk_parents', column: 'parent_id', on_delete: :cascade, key: 'id')

      expect(ids('fk_children')).to eq([1, 2, 3])
      expect(ids('fk_parents')).to eq([1, 2])
      foreign_keys = constraints('fk_children')
      expect(foreign_keys.size).to eq(1)
      expect(foreign_keys.first.values_at(0, 2)).to eq(['f', true])
      expect(logged).to include('fk_children: removed 2 row(s) pointing at a missing fk_parents row (parent_id)')
      expect { connection.execute('INSERT INTO fk_children (id, parent_id) VALUES (50, 902)') }
        .to raise_error(ActiveRecord::InvalidForeignKey)

      logged.clear
      migration.enforce_foreign_key('fk_children', 'fk_parents', column: 'parent_id', on_delete: :cascade, key: 'id')

      expect(ids('fk_children')).to eq([1, 2, 3])
      expect(constraints('fk_children')).to eq(foreign_keys)
      expect(logged).to include('fk_children: removed 0 row(s) pointing at a missing fk_parents row (parent_id)')
      expect(logged.grep(/add_foreign_key/)).to eq([])
    end
  end

  describe '#delete_duplicates and #build_unique_index' do
    let(:index) { 'index_dup_items_on_a_and_b' }
    let(:yielded) { [] }

    before do
      connection.execute('CREATE TABLE dup_items (id bigserial PRIMARY KEY, a integer, b integer)')
      # Inserted highest id first, so the lowest key is not the first row on disk.
      connection.execute(<<~SQL.squish)
        INSERT INTO dup_items (id, a, b) VALUES
          (3, 1, 1), (2, 1, 1), (1, 1, 1),
          (4, 1, 2),
          (6, 2, 1), (5, 2, 1),
          (7, NULL, 1), (8, NULL, 1),
          (9, 1, NULL), (10, 1, NULL)
      SQL
    end

    def build
      migration.build_unique_index('dup_items', %w[a b], name: index) do
        yielded << true
        migration.delete_duplicates('dup_items', %w[a b], key: 'id')
      end
    end

    it 'dedupes keeping the lowest key and builds a valid unique index, retrying then re-raising' do
      build

      expect(ids('dup_items')).to eq([1, 4, 5, 7, 8, 9, 10])
      expect(indexes('dup_items')).to match([[index, true, true, a_string_including('UNIQUE INDEX', '(a, b)')]])
      expect(logged).to include('dup_items: removed 3 row(s) duplicating (a, b)')

      # Run again: the valid index is kept as it is and the block is not run.
      yielded.clear
      build
      expect(yielded).to eq([])

      # A duplicate arriving during every build: retried INDEX_ATTEMPTS times, then raised.
      connection.execute("DROP INDEX #{index}")
      yielded.clear
      logged.clear
      allow(migration).to receive(:add_index).and_raise(ActiveRecord::RecordNotUnique)

      expect { build }.to raise_error(ActiveRecord::RecordNotUnique)
      attempts = DbIntegrity::SafeConstraints::INDEX_ATTEMPTS
      expect(migration).to have_received(:add_index).exactly(attempts).times
      expect(yielded.size).to eq(attempts)
      expect(logged.grep(/a duplicate arrived during the index build/))
        .to eq(['dup_items: a duplicate arrived during the index build, cleaning up and retrying'] * (attempts - 1))
    end

    it 'retries after one RecordNotUnique and stops once the build succeeds' do
      calls = 0
      allow(migration).to receive(:add_index) do
        calls += 1
        raise ActiveRecord::RecordNotUnique if calls == 1
      end

      expect { build }.not_to raise_error
      expect(calls).to eq(2)
      expect(yielded.size).to eq(2)
    end

    it 'drops an INVALID index of the same name and rebuilds it' do
      leave_invalid_unique_index('dup_items', 'a, b', index)

      build

      expect(logged).to include("dup_items: dropping INVALID index #{index} left by a failed build")
      expect(indexes('dup_items')).to match([[index, true, true, a_string_including('UNIQUE INDEX', '(a, b)')]])
      expect(ids('dup_items')).to eq([1, 4, 5, 7, 8, 9, 10])
    end

    it 'keeps one row of each duplicate group by ctid when no key is given' do
      migration.delete_duplicates('dup_items', %w[a b])

      expect(connection.select_rows('SELECT a, b, count(*) FROM dup_items GROUP BY a, b ORDER BY 1, 2'))
        .to eq([[1, 1, 1], [1, 2, 1], [1, nil, 2], [2, 1, 1], [nil, 1, 2]])
    end
  end

  describe '#delete_in_batches' do
    before do
      stub_const('DbIntegrity::SafeConstraints::BATCH_SIZE', 2)
      connection.execute(
        'CREATE TABLE batch_items (id bigserial PRIMARY KEY, doomed boolean NOT NULL, payload text, amount integer)'
      )
    end

    let(:seeded) { %w[qxv-alpha qxv-bravo qxv-charlie qxv-delta qxv-echo 48213 48214 48215] }

    it 'delete_in_batches removes every batch and logs only a count' do
      connection.execute(<<~SQL.squish)
        INSERT INTO batch_items (id, doomed, payload, amount) VALUES
          (1, true, 'qxv-alpha', 48213), (2, true, 'qxv-bravo', 48214), (3, false, 'qxv-charlie', 48215),
          (4, true, 'qxv-delta', 48213), (5, true, 'qxv-echo', 48214), (6, false, 'qxv-alpha', 48215),
          (7, true, 'qxv-bravo', 48213)
      SQL

      removed = migration.delete_in_batches('batch_items', 'marked doomed', key: 'id', where: 'doomed')

      expect(removed).to eq(5)
      expect(ids('batch_items')).to eq([3, 6])
      expect(logged).to include('batch_items: removed 5 row(s) marked doomed')
      expect(logged.select { |line| seeded.any? { |value| line.to_s.include?(value) } }).to eq([])
    end

    it 'keeps going when a batch is exactly BATCH_SIZE and returns 0 when nothing matches' do
      connection.execute(
        'INSERT INTO batch_items (id, doomed) VALUES (1, true), (2, true), (3, true), (4, true), (5, false)'
      )

      expect(migration.delete_in_batches('batch_items', 'marked doomed', key: 'id', where: 'doomed')).to eq(4)
      expect(ids('batch_items')).to eq([5])
      expect(migration.delete_in_batches('batch_items', 'marked doomed', key: 'id', where: 'doomed')).to eq(0)
      expect(logged).to include('batch_items: removed 0 row(s) marked doomed')
    end
  end

  describe '#with_lock_retries' do
    let(:attempts) { DbIntegrity::SafeConstraints::LOCK_ATTEMPTS }

    before { stub_const('DbIntegrity::SafeConstraints::LOCK_RETRY_SLEEP', 0) }

    it 'with_lock_retries retries, gives up after LOCK_ATTEMPTS, and always resets lock_timeout' do
      before_call = lock_timeout

      # Success: the block runs under the short lock timeout, which is reset afterwards.
      inside = migration.with_lock_retries { lock_timeout }
      expect(inside).to eq(DbIntegrity::SafeConstraints::LOCK_TIMEOUT)
      expect(lock_timeout).to eq(before_call)

      # A lock that frees up on the third try: retried, then the block's value is returned.
      tries = 0
      result = migration.with_lock_retries do
        tries += 1
        raise ActiveRecord::LockWaitTimeout if tries < 3

        :done
      end
      expect(result).to eq(:done)
      expect(tries).to eq(3)
      expect(lock_timeout).to eq(before_call)

      # A lock that never frees up: LOCK_ATTEMPTS tries, then the error, with lock_timeout reset.
      tries = 0
      expect do
        migration.with_lock_retries do
          tries += 1
          raise ActiveRecord::LockWaitTimeout
        end
      end.to raise_error(ActiveRecord::LockWaitTimeout)
      expect(tries).to eq(attempts)
      expect(lock_timeout).to eq(before_call)
    end

    it 'calls with_lock_timeout LOCK_ATTEMPTS times before re-raising' do
      allow(migration).to receive(:with_lock_timeout).and_raise(ActiveRecord::LockWaitTimeout)

      expect { migration.with_lock_retries { :never } }.to raise_error(ActiveRecord::LockWaitTimeout)
      expect(migration).to have_received(:with_lock_timeout).exactly(attempts).times
    end

    it 'resets lock_timeout when the block raises something other than a lock timeout' do
      before_call = lock_timeout

      expect { migration.with_lock_retries { raise ArgumentError, 'boom' } }.to raise_error(ArgumentError)
      expect(lock_timeout).to eq(before_call)
    end
  end

  describe '#build_lookup_index' do
    before do
      connection.execute('CREATE TABLE lk_items (id bigserial PRIMARY KEY, a integer)')
      connection.execute('INSERT INTO lk_items (id, a) VALUES (1, 7), (2, 7), (3, 8)')
    end

    it 'build_lookup_index builds a plain index and skips a missing table' do
      migration.build_lookup_index('lk_items', 'a')

      expect(indexes('lk_items'))
        .to match([['index_lk_items_on_a', false, true, a_string_including('INDEX index_lk_items_on_a', '(a)')]])
      expect(indexes('lk_items').first.last).not_to include('UNIQUE')

      allow(migration).to receive(:add_index).and_call_original
      migration.build_lookup_index('gone_items', 'a')

      expect(logged).to include('gone_items: table is gone (dropped by a later migration), no index to build')
      expect(migration).not_to have_received(:add_index)
      expect(connection.select_value("SELECT to_regclass('index_gone_items_on_a')")).to be_nil
    end

    it 'drops an INVALID index of the same name and builds the plain one' do
      leave_invalid_unique_index('lk_items', 'a', 'index_lk_items_on_a')

      migration.build_lookup_index('lk_items', 'a')

      expect(logged).to include('lk_items: dropping INVALID index index_lk_items_on_a left by a failed build')
      expect(indexes('lk_items')).to match([['index_lk_items_on_a', false, true, a_string_including('(a)')]])
    end
  end

  # QA (S2F-135): properties the module's comments promise that the examples
  # above do not observe. Each one fails if the helper drops the step.
  describe 'safety properties (QA)' do
    it 'enforce_not_null adds the check NOT VALID before deleting and validates it before SET NOT NULL' do
      connection.execute('CREATE TABLE nn_items (id bigserial PRIMARY KEY, label integer)')
      connection.execute('INSERT INTO nn_items (id, label) VALUES (1, 41), (2, NULL)')
      at_delete = nil
      at_set_not_null = nil
      allow(migration).to receive(:delete_in_batches).and_wrap_original do |original, *args, **kwargs|
        at_delete = constraints('nn_items')
        original.call(*args, **kwargs)
      end
      allow(migration).to receive(:change_column_null).and_wrap_original do |original, *args|
        at_set_not_null = constraints('nn_items')
        original.call(*args)
      end

      migration.enforce_not_null('nn_items', 'label', key: 'id')

      # New NULLs are refused before the existing ones are deleted (no window) ...
      expect(at_delete).to eq([['c', 'nn_items_label_not_null', false]])
      # ... and SET NOT NULL reuses a validated check instead of scanning under ACCESS EXCLUSIVE.
      expect(at_set_not_null).to eq([['c', 'nn_items_label_not_null', true]])
      expect(constraints('nn_items')).to eq([])
    end

    it 'enforce_foreign_key adds the key before deleting orphans and honours on_delete' do
      connection.execute('CREATE TABLE fk_parents (id bigserial PRIMARY KEY)')
      connection.execute('CREATE TABLE fk_children (id bigserial PRIMARY KEY, parent_id bigint)')
      connection.execute('INSERT INTO fk_parents (id) VALUES (1), (2)')
      connection.execute('INSERT INTO fk_children (id, parent_id) VALUES (1, 1), (2, 2), (3, 900)')
      at_delete = nil
      allow(migration).to receive(:delete_in_batches).and_wrap_original do |original, *args, **kwargs|
        at_delete = constraints('fk_children').map { |type, _name, valid| [type, valid] }
        original.call(*args, **kwargs)
      end

      migration.enforce_foreign_key('fk_children', 'fk_parents', column: 'parent_id', on_delete: :cascade, key: 'id')

      expect(at_delete).to eq([['f', false]])
      expect(connection.select_value(
               "SELECT confdeltype FROM pg_constraint WHERE conrelid = to_regclass('fk_children') AND contype = 'f'"
             )).to eq('c')
      connection.execute('DELETE FROM fk_parents WHERE id = 1')
      expect(ids('fk_children')).to eq([2])
    end

    it 'builds and drops indexes concurrently' do
      connection.execute('CREATE TABLE lk_items (id bigserial PRIMARY KEY, a integer, b integer)')
      connection.execute('INSERT INTO lk_items (id, a, b) VALUES (1, 7, 1), (2, 7, 1), (3, 8, 2)')
      leave_invalid_unique_index('lk_items', 'a', 'index_lk_items_on_a')
      allow(migration).to receive(:add_index).and_call_original
      allow(migration).to receive(:remove_index).and_call_original

      migration.build_lookup_index('lk_items', 'a')
      migration.build_unique_index('lk_items', %w[a b], name: 'index_lk_items_on_a_and_b') do
        migration.delete_duplicates('lk_items', %w[a b], key: 'id')
      end

      expect(migration).to have_received(:remove_index)
        .with('lk_items', hash_including(name: 'index_lk_items_on_a', algorithm: :concurrently))
      expect(migration).to have_received(:add_index)
        .with('lk_items', 'a', hash_including(name: 'index_lk_items_on_a', algorithm: :concurrently))
      expect(migration).to have_received(:add_index)
        .with('lk_items', %w[a b], hash_including(unique: true, algorithm: :concurrently))
      expect(migration).to have_received(:add_index).twice
      expect(indexes('lk_items').map { |name, unique, valid, _def| [name, unique, valid] })
        .to eq([['index_lk_items_on_a', false, true], ['index_lk_items_on_a_and_b', true, true]])
    end
  end
end
