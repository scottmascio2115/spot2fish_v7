# frozen_string_literal: true

require 'spec_helper'
require_relative '../../script/agent_loop/migration_guard'
require_relative 'diff_helpers'

RSpec.describe AgentLoop::MigrationGuard do
  include DiffHelpers

  let(:path) { 'db/migrate/20270101000000_change_things.rb' }
  let(:schema) { { 'db/schema.rb' => { added: { 13 => 'ActiveRecord::Schema[8.0].define(version: 2027_01_01_000000) do' } } } }

  def guard(body, extra: schema, existing: %w[spots users])
    src = "# frozen_string_literal: true\n\nclass ChangeThings < ActiveRecord::Migration[8.0]\n#{body}\nend\n"
    diff = build_diff({ path => { status: :added, added: src.lines.map(&:chomp) } }.merge(extra))
    described_class.new(diff: diff, existing_tables: existing, base_schema_version: 20_261_211_120_000)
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
end
