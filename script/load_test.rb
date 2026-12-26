#!/usr/bin/env ruby
# frozen_string_literal: true

# Load tests: boots the app the way Heroku runs it (production mode, the
# Procfile's command, one process, the default threads), fills a database with
# the size we're aiming for and opens pages at a fixed rate. Fails when a goal
# in script/load_test/goals.yml is missed.
#
#   ruby script/load_test.rb evening           # the busiest evening we plan for
#   ruby script/load_test.rb azure_slow        # the same evening, Azure hanging
#   ruby script/load_test.rb azure_throttled   # the same evening, Azure says 429
#   ruby script/load_test.rb capacity          # where it stops keeping up (reports, never fails)
#
# Expects what the runtime smoke expects (script/runtime_smoke.rb), with
# DATABASE_URL naming a database called *load_test*, which it empties. It only
# ever talks to the server it started on this machine: there is no option to
# aim it at a deployed app, on purpose.

require 'yaml'
require 'time'
require_relative 'runtime_smoke/harness'
require_relative 'load_test/traffic'
require_relative 'load_test/azure_stand_in'
require_relative 'load_test/stages'

names = ARGV.empty? ? %w[evening azure_slow azure_throttled] : ARGV
unknown = names - LoadTest::Stages::NAMES
abort "Unknown stage(s): #{unknown.join(', ')}. Known: #{LoadTest::Stages::NAMES.join(', ')}" if unknown.any?
local = %r{\A\w+://(?:[^@/]*@)?(?:localhost|127\.0\.0\.1)?(?::\d+)?/[^/?]*load_test[^/?]*(?:\?|\z)}
unless ENV['DATABASE_URL'].to_s.match?(local)
  abort 'DATABASE_URL must name a local database called *load_test* (it is emptied).'
end

$stdout.sync = true
exit LoadTest::Stages.new.run(names) ? 0 : 1
