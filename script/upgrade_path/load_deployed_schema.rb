# frozen_string_literal: true

# Loads a db/schema.rb from another commit into the database at DATABASE_URL,
# for bin/ci-upgrade-path.
#
#   bundle exec ruby script/upgrade_path/load_deployed_schema.rb <schema.rb> <versions file>
#
# Active Record only, never the app: the point is a database that today's code
# has not touched yet. Loading a schema file also fills `schema_migrations`
# with every migration version up to the file's own version; the versions file
# (one per line, the migrations that existed at that commit) is what that must
# come out as, and anything else is a failure, because the release command
# decides what to run from that table alone.

require 'active_record'

schema_file, versions_file = ARGV
abort 'usage: load_deployed_schema.rb <schema.rb> <versions file>' unless schema_file && versions_file

ActiveRecord::Base.establish_connection(ENV.fetch('DATABASE_URL'))
ActiveRecord::Schema.verbose = false
load File.expand_path(schema_file)

connection = ActiveRecord::Base.connection
recorded = connection.select_values('SELECT version FROM schema_migrations').sort
deployed = File.readlines(versions_file, chomp: true).reject(&:empty?).sort
unless recorded == deployed
  abort "schema_migrations does not match the deployed commit's migrations.\n  " \
        "only in the database: #{(recorded - deployed).inspect}\n  only at the commit: #{(deployed - recorded).inspect}"
end

tables = connection.tables - %w[schema_migrations ar_internal_metadata]
puts "ok: deployed schema loaded (#{tables.size} tables, #{recorded.size} migration versions recorded, " \
     "newest #{recorded.last})"
