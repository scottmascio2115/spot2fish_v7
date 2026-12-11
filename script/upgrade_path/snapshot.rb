# frozen_string_literal: true

# Writes every row of every table in the database at DATABASE_URL to a JSON
# file, for bin/ci-upgrade-path to compare before and after the migrations.
#
#   bundle exec ruby script/upgrade_path/snapshot.rb <out.json>
#
# Plain SQL through the pg driver, no models: what is recorded is what is in
# the database, not what today's code makes of it. Each row is Postgres's own
# JSON rendering of the row (`to_jsonb`), so two snapshots of an unchanged row
# are equal as strings whatever the column types.

require 'json'
require 'pg'

out = ARGV.fetch(0) { abort 'usage: snapshot.rb <out.json>' }
# Rails' own bookkeeping, which the migrations are meant to change.
SKIP = %w[schema_migrations ar_internal_metadata].freeze

connection = PG.connect(ENV.fetch('DATABASE_URL'))
tables = connection.exec(<<~SQL).column_values(0) - SKIP
  SELECT tablename FROM pg_tables WHERE schemaname = 'public' ORDER BY tablename
SQL

snapshot = tables.to_h do |table|
  quoted = connection.quote_ident(table)
  columns = connection.exec_params(<<~SQL, [table]).column_values(0)
    SELECT column_name FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = $1 ORDER BY ordinal_position
  SQL
  rows = connection.exec("SELECT to_jsonb(t)::text FROM #{quoted} t").column_values(0).map { |row| JSON.parse(row) }
  [table, { 'columns' => columns, 'rows' => rows }]
end

File.write(out, JSON.generate(snapshot))
total = snapshot.sum { |_, data| data['rows'].size }
puts "ok: snapshot of #{tables.size} tables, #{total} rows -> #{out}"
