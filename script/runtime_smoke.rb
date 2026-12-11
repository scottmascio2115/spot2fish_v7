#!/usr/bin/env ruby
# frozen_string_literal: true

# Runtime smoke checks: boot the app in production mode behind the real
# config/puma.rb and assert behaviour over HTTP. This is the automated stand-in
# for "deploy it somewhere and look", run by .github/workflows/runtime-smoke.yml.
#
#   ruby script/runtime_smoke.rb puma
#   ruby script/runtime_smoke.rb redis   # needs RUNTIME_SMOKE_REDIS_STOP / _START
#   ruby script/runtime_smoke.rb sentry
#
# Two more stages run the image Heroku's buildpacks built, in containers, for
# .github/workflows/heroku-build.yml (they need HEROKU_IMAGE and Docker, and
# are not part of the default set):
#
#   ruby script/runtime_smoke.rb heroku_image         # release, web, HTTP checks
#   ruby script/runtime_smoke.rb heroku_image_photos  # image processing in the image
#
# Expects what a deploy has: a migrated database (DATABASE_URL), a Redis
# (REDIS_URL), precompiled assets, and the production environment's variables
# (the workflow uses the same placeholders as the "Production boot" CI job).
# Uses no secrets and reaches nothing outside the machine. Server logs land in
# tmp/runtime_smoke/.

require 'fileutils'
require_relative 'runtime_smoke/harness'
require_relative 'runtime_smoke/puma_stage'
require_relative 'runtime_smoke/redis_stage'
require_relative 'runtime_smoke/sentry_stage'
require_relative 'runtime_smoke/heroku_image_stage'

STAGES = {
  'puma' => RuntimeSmoke::PumaStage,
  'redis' => RuntimeSmoke::RedisStage,
  'sentry' => RuntimeSmoke::SentryStage,
  'heroku_image' => RuntimeSmoke::HerokuImageStage,
  'heroku_image_photos' => RuntimeSmoke::HerokuImagePhotosStage
}.freeze
DEFAULT_STAGES = %w[puma redis sentry].freeze

names = ARGV.empty? ? DEFAULT_STAGES : ARGV
unknown = names - STAGES.keys
abort "Unknown stage(s): #{unknown.join(', ')}. Known: #{STAGES.keys.join(', ')}" if unknown.any?

$stdout.sync = true
begin
  names.each { |name| STAGES.fetch(name).run }
  puts "\nRuntime smoke passed: #{names.join(', ')}"
rescue RuntimeSmoke::Failure => e
  warn "\nFAILED: #{e.message}"
  exit 1
end
