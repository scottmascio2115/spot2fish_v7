#!/usr/bin/env ruby
# frozen_string_literal: true

# Rollback safety check: can the release production runs today keep serving
# once main's migrations have been applied to its database?
#
# A platform rollback swaps the code back and leaves the database where the
# newer release's migrations put it. So the old code has to work on the new
# schema, and for a few minutes around a deploy or a rollback both releases
# answer requests for the same visitors, with the same cookies and the same
# cache. This script runs both situations for real:
#
#   ruby script/rollback_safety.rb old     # old release alone on the migrated database
#   ruby script/rollback_safety.rb mixed   # old and new side by side (after `old`: it reads what that stage wrote)
#
# It expects what .github/workflows/rollback-safety.yml prepares:
#   * OLD_RELEASE_DIR        a checkout of the old release, bundle installed,
#                            assets precompiled, placeholder credentials written
#                            (script/rollback_safety/placeholder_credentials.rb)
#   * OLD_RELEASE_RUBY_BIN   the bin directory of the Ruby that release needs
#   * NEW_RELEASE_RUBY_BIN   the bin directory of this checkout's Ruby
#   * DATABASE_URL           a database created with the old schema, seeded by
#                            the old code (script/rollback_safety/seed.rb), then
#                            migrated with this checkout's `rails db:migrate`
#   * REDIS_URL              the cache both releases share
#   * ROLLBACK_SAFETY_PASSWORD  the seeded users' password
#
# Any 5xx fails the run, and so does a schema-shaped exception in a server log.
# No secrets are used. Outbound HTTP from the servers is pointed at a dead
# local proxy, so nothing outside the machine is contacted. Server logs land in
# tmp/rollback_safety/. docs/deploy_runbook.md explains how to read a failure.

require_relative 'rollback_safety/harness'
require_relative 'rollback_safety/journeys'

module RollbackSafety
  STAGES = %w[old mixed].freeze

  module_function

  def releases
    old = Release.new(name: 'old-release', dir: ENV.fetch('OLD_RELEASE_DIR'),
                      ruby_bin: ENV.fetch('OLD_RELEASE_RUBY_BIN'))
    new = Release.new(name: 'new-release', dir: ROOT, ruby_bin: ENV.fetch('NEW_RELEASE_RUBY_BIN'))
    [old, new]
  end

  # What both web processes get. One SECRET_KEY_BASE for both, as in production
  # where a rollback keeps the config: that is what makes cookies written by
  # one release readable (or not) by the other. Generated per run.
  def server_env
    @server_env ||= {
      'SECRET_KEY_BASE' => SecureRandom.hex(64),
      # Would make each release invent its own secret and ignore the one above.
      'SECRET_KEY_BASE_DUMMY' => nil,
      'DATABASE_URL' => ENV.fetch('DATABASE_URL'),
      'REDIS_URL' => ENV.fetch('REDIS_URL'),
      'AZURE_STORAGE_ACCOUNT_NAME' => 'placeholder',
      'AZURE_STORAGE_ACCESS_KEY' => 'cGxhY2Vob2xkZXI=',
      'RAILS_LOG_LEVEL' => 'info',
      # Geocoding, link previews and the like must not leave the machine.
      'http_proxy' => 'http://127.0.0.1:9', 'https_proxy' => 'http://127.0.0.1:9',
      'no_proxy' => 'localhost,127.0.0.1'
    }
  end

  # Config vars that only the new release reads. The runbook has them set on
  # the app around a deploy, and a platform rollback can leave them in place,
  # so the old release is started with all of them: it has to ignore them.
  NEW_RELEASE_CONFIG = {
    'ACTIVE_JOB_QUEUE_ADAPTER' => 'async', 'SKIP_STORAGE_VERIFY' => '1', 'ALLOWED_HOSTS' => 'www.example.test',
    'APP_HOST' => 'www.example.test', 'SENTRY_TRACES_SAMPLE_RATE' => '0',
    'SOLID_QUEUE_SUPERVISOR_MODE' => 'async', 'SOLID_QUEUE_SHUTDOWN_TIMEOUT' => '15'
  }.freeze

  def env_for(release)
    release.name == 'old-release' ? server_env.merge(NEW_RELEASE_CONFIG) : server_env
  end

  def with_servers(stage, *releases)
    flush_cache(ENV.fetch('REDIS_URL'))
    servers = releases.map { |release| Server.new(release, env_for(release), log_name: "#{stage}-#{release.name}") }
    servers.each do |server|
      server.start
      puts "  up   #{server.release.name} (Rails #{server.release.version}) on port #{server.port}"
    end
    begin
      yield(*servers)
    rescue Failure => e
      logged = servers.flat_map do |server|
        server.schema_errors.first(5).map { |line| "#{server.release.name}: #{line}" }
      end
      raise Failure, [e.message, *logged].join("\n  ")
    end
    servers.each do |server|
      errors = server.schema_errors
      check("#{server.release.name}: no schema-shaped exception in the server log") do
        errors.empty? || raise(Failure, "#{server.release.name} logged:\n  #{errors.first(10).join("\n  ")}")
      end
    end
  ensure
    servers&.each(&:stop)
  end

  # The old config/puma.rb loads the Solid Queue plugin whenever
  # SOLID_QUEUE_IN_PUMA is set, to any value, and the old bundle has no such
  # gem. The runbook therefore forbids setting it while this release is the
  # rollback target. This keeps that rule honest: when the deployed release
  # moves to one that copes, this check fails and the rule can go.
  def solid_queue_in_puma_hazard(old)
    lockfile = File.read(File.join(old.dir, 'Gemfile.lock'))
    return puts('  skip the old release has the Solid Queue plugin') if lockfile.include?(' solid_queue ')

    server = Server.new(old, env_for(old).merge('SOLID_QUEUE_IN_PUMA' => '0'), log_name: 'old-solid-queue-var')
    booted = begin
      server.start
    rescue Failure
      false
    end
    check('old release does not boot with SOLID_QUEUE_IN_PUMA set (documented in docs/deploy_runbook.md)') { !booted }
  ensure
    server&.stop
  end

  def run(stage)
    old, new = releases
    case stage
    when 'old'
      step("Old release (Rails #{old.version}) alone on the migrated database") do
        with_servers(stage, old) { |server| Journeys::OldOnNewSchema.new(server).run }
      end
      step('The one config var that must not survive a rollback') { solid_queue_in_puma_hazard(old) }
    when 'mixed'
      step("Old (Rails #{old.version}) and new (Rails #{new.version}) releases side by side") do
        with_servers(stage, old, new) { |old_server, new_server| Journeys::SideBySide.new(old_server, new_server).run }
      end
    end
  end
end

names = ARGV.empty? ? RollbackSafety::STAGES : ARGV
unknown = names - RollbackSafety::STAGES
abort "Unknown stage(s): #{unknown.join(', ')}. Known: #{RollbackSafety::STAGES.join(', ')}" if unknown.any?

$stdout.sync = true
begin
  names.each { |name| RollbackSafety.run(name) }
  puts "\nRollback safety passed: #{names.join(', ')}"
rescue RollbackSafety::Failure => e
  warn "\nFAILED: #{e.message}"
  exit 1
end
