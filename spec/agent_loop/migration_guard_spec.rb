# frozen_string_literal: true

require 'spec_helper'
require 'tmpdir'
require 'stringio'
require_relative '../../script/agent_loop/migration_guard'
require_relative 'diff_helpers'

RSpec.describe AgentLoop::MigrationGuard do
  include DiffHelpers

  let(:path) { 'db/migrate/20270101000000_change_things.rb' }
  let(:schema) { { 'db/schema.rb' => { added: { 13 => 'ActiveRecord::Schema[8.0].define(version: 2027_01_01_000000) do' } } } }

  def guard(body, extra: schema, existing: %w[spots users], approved: [])
    src = "# frozen_string_literal: true\n\nclass ChangeThings < ActiveRecord::Migration[8.0]\n#{body}\nend\n"
    diff = build_diff({ path => { status: :added, added: src.lines.map(&:chomp) } }.merge(extra))
    described_class.new(diff: diff, existing_tables: existing, base_schema_version: 20_261_211_120_000,
                        approved_drops: approved)
  end

  def change(line, **) = guard("  def change\n    #{line}\n  end", **)
  def up_down(line) = guard("  def up\n    #{line}\n  end\n\n  def down; end")
  def rules(guard) = guard.findings.map(&:rule)

  it 'passes a concurrent index with the transaction disabled' do
    g = guard("  disable_ddl_transaction!\n\n  def change\n    add_index :spots, :x, algorithm: :concurrently\n  end")
    expect(g.verdict).to eq(:pass)
  end

  it 'passes a new table with its own indexes' do
    g = change("create_table :tides do |t|\n      t.string :name\n    end\n    add_index :tides, :name")
    expect(g.verdict).to eq(:pass)
  end

  it 'fails a blocking index on a live table' do
    g = change('add_index :spots, :x')
    expect(g.verdict).to eq(:fail)
    expect(rules(g)).to include(:blocking_index)
  end

  it 'fails NOT NULL set straight onto a live table, but not when a rollback relaxes it' do
    expect(rules(up_down('change_column_null :spots, :name, false'))).to include(:blocking_not_null)
    expect(rules(change('change_column_null :tides, :name, false',
                        existing: %w[spots]))).not_to include(:blocking_not_null)

    relaxed = guard("  def up\n    enforce_not_null(:spots, :name)\n  end\n\n  " \
                    "def down\n    change_column_null :spots, :name, true\n  end")
    expect(rules(relaxed)).not_to include(:blocking_not_null)
  end

  it 'fails a check constraint that validates a live table in one step' do
    expect(rules(change("add_check_constraint :spots, 'lat IS NOT NULL', name: 'c'"))).to include(:validating_check)
    safe = change("add_check_constraint :spots, 'lat IS NOT NULL', name: 'c', validate: false")
    expect(rules(safe)).not_to include(:validating_check)
  end

  it 'fails a migration without the frozen string literal comment' do
    diff = build_diff({ path => { status: :added, added: ['class ChangeThings < ActiveRecord::Migration[8.0]', 'end'] } }
                        .merge(schema))
    g = described_class.new(diff: diff, existing_tables: %w[spots], base_schema_version: 20_261_211_120_000)

    expect(g.verdict).to eq(:fail)
    expect(rules(g)).to include(:frozen_string_literal)
  end

  it 'fails a concurrent index inside a transaction' do
    expect(rules(change('add_index :spots, :x, algorithm: :concurrently'))).to include(:concurrent_in_transaction)
  end

  it 'fails renames and NOT NULL without default on live tables' do
    expect(rules(change('rename_column :spots, :a, :b'))).to include(:breaks_old_code)
    expect(rules(change('add_column :spots, :c, :string, null: false'))).to include(:not_null_without_default)
    expect(rules(change("add_column :spots, :c, :string, null: false, default: ''")))
      .not_to include(:not_null_without_default)
  end

  it 'fails irreversible migrations' do
    expect(rules(guard("  def up\n    add_column :spots, :c, :string\n  end"))).to include(:irreversible)
    expect(rules(change("execute 'UPDATE spots SET c = 1'"))).to include(:irreversible)
  end

  it 'is a hard stop when it deletes data, but not for a down that undoes an add' do
    expect(change('remove_column :spots, :c, :string').verdict).to eq(:hard_stop)
    expect(up_down('Spot.where(x: nil).delete_all').verdict).to eq(:hard_stop)
    undo = guard("  def up\n    add_column :spots, :c, :string\n  end\n\n  " \
                 "def down\n    remove_column :spots, :c\n  end")
    expect(undo.verdict).to eq(:pass)
  end

  it 'warns on backfills and fails when schema.rb is not updated' do
    expect(rules(up_down('Spot.find_each { |s| s.update_column(:c, 1) }'))).to include(:backfill_in_migration)
    expect(rules(change('add_column :spots, :c, :string', extra: {}))).to include(:schema_not_updated)
  end

  it 'fails when an existing migration is edited' do
    diff = build_diff('db/migrate/20200101000000_old.rb' => { added: { 3 => 'x' } })
    g = described_class.new(diff: diff, existing_tables: [])
    expect(rules(g)).to include(:edited_old_migration)
  end

  # Scott, 2026-12-28 ("Yes, draft them"): one table deletion passes when he
  # approved that table in that migration file. Nothing else is waived.
  describe 'a table drop Scott approved' do
    def drop(statement, migration: path, table: 'old_things', extra: schema)
      body = "  def up\n    #{statement}\n  end\n\n  def down\n    create_table :old_things\n  end"
      guard(body, extra: extra, approved: [{ 'migration' => migration, 'table' => table, 'date' => '2026-12-17' }])
    end

    it 'passes, and still says in the report what is dropped and when it was approved' do
      ['drop_table :old_things', 'drop_table "old_things"', "drop_table('old_things', if_exists: true)",
       'with_lock_retries { drop_table :old_things, if_exists: true }'].each do |line|
        g = drop(line)
        expect(g.verdict).to eq(:pass), line
        expect(g.report).to match(/WARN approved_table_drop .*`old_things`.*2026-12-17/), line
      end
    end

    it 'is still a hard stop when the approval is for another migration or another table' do
      expect(drop('drop_table :old_things', migration: 'db/migrate/20270101000001_change_things.rb').verdict)
        .to eq(:hard_stop)
      expect(drop('drop_table :old_things', table: 'things').verdict).to eq(:hard_stop)
      expect(drop('drop_table :old_things_archive').verdict).to eq(:hard_stop)
    end

    it 'is still a hard stop when the same migration deletes anything else' do
      ['drop_table :users', 'drop_table :old_things', 'drop_join_table :spots, :users',
       'remove_column :users, :name', 'remove_reference :spots, :user', 'User.where(admin: false).delete_all',
       "execute 'DROP TABLE users'", "execute 'DELETE FROM users'", "execute 'TRUNCATE users'"].each do |line|
        expect(drop("drop_table :old_things\n    #{line}").verdict).to eq(:hard_stop), line
        expect(drop("drop_table :old_things; #{line}").verdict).to eq(:hard_stop), line
      end
    end

    it 'is still a hard stop for any form of the drop that could reach further than that table' do
      ['drop_table :old_things, :users', "drop_table :old_things,\n      :users", 'drop_table(:old_things, :users)',
       'drop_table :old_things, force: :cascade', 'drop_table :old_things, if_exists: true, force: :cascade',
       '%i[old_things users].each { |t| drop_table t }', 'other.drop_table :old_things',
       "execute 'DROP TABLE old_things CASCADE'"].each do |line|
        expect(drop(line).verdict).to eq(:hard_stop), line
      end
    end

    it 'still runs every other check on that migration' do
      g = drop("drop_table :old_things\n    add_index :spots, :x\n    rename_column :spots, :a, :b", extra: {})
      expect(g.verdict).to eq(:fail)
      expect(rules(g)).to include(:blocking_index, :breaks_old_code, :schema_not_updated)

      one_way = guard("  def up\n    drop_table :old_things\n  end",
                      approved: [{ 'migration' => path, 'table' => 'old_things', 'date' => '2026-12-17' }])
      expect(one_way.verdict).to eq(:fail)
      expect(rules(one_way)).to include(:irreversible)
    end
  end

  describe '.cli and the approved list' do
    around { |example| Dir.mktmpdir { |dir| Dir.chdir(dir) { example.run } } }

    let(:entry) do
      { 'migration' => path, 'table' => 'old_things', 'date' => '2026-12-17', 'scott' => 'drop it' }
    end
    let(:list_path) { AgentLoop::ApprovedTableDrops::PATH }

    def git(*) = system('git', '-c', 'user.name=t', '-c', 'user.email=t@example.test', *, exception: true)

    def put(file, text)
      FileUtils.mkdir_p(File.dirname(file))
      File.write(file, text)
    end

    def commit(message)
      git('add', '-A')
      git('commit', '-q', '--no-gpg-sign', '-m', message)
    end

    def on_main(list)
      git('init', '-q', '-b', 'trunk')
      put('db/schema.rb', "ActiveRecord::Schema[8.1].define(version: 2026_12_11_120000) do\n  " \
                          "create_table \"old_things\"\nend\n")
      put(list_path, list) if list
      commit('main')
    end

    def guard_a_drop_card(list: nil)
      git('checkout', '-q', '-b', 'card')
      put('db/schema.rb', "ActiveRecord::Schema[8.1].define(version: 2027_01_01_000000) do\nend\n")
      put(path, "# frozen_string_literal: true\n\nclass ChangeThings < ActiveRecord::Migration[8.1]\n  def up\n    " \
                "drop_table :old_things\n  end\n\n  def down\n    create_table :old_things\n  end\nend\n")
      put(list_path, list) if list
      commit('card')
      described_class.cli(%w[--base trunk --head card], out: StringIO.new)
    end

    it 'passes when the approval is already on the base' do
      on_main(YAML.dump('approved' => [entry]))
      expect(guard_a_drop_card).to eq(0)
    end

    it 'stops when the branch adds the approval itself, so a card cannot approve its own drop' do
      on_main(YAML.dump('approved' => []))
      expect(guard_a_drop_card(list: YAML.dump('approved' => [entry]))).to eq(2)
    end

    it 'stops when the base has no list' do
      on_main(nil)
      expect(guard_a_drop_card).to eq(2)
    end

    it 'stops when the list on the base does not parse' do
      on_main("approved: [\n")
      expect(guard_a_drop_card).to eq(2)
    end
  end
end
