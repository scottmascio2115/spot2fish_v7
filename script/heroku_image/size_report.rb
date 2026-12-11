#!/usr/bin/env ruby
# frozen_string_literal: true

# Reports how big the image built by Heroku's buildpacks is, and how big the
# same content would be as a slug, for .github/workflows/heroku-build.yml.
#
#   ruby script/heroku_image/size_report.rb <image> <builder>
#
# A slug is the gzipped tarball of the app directory after the build: the
# repository, the installed gems, Ruby, Node.js, node_modules and the compiled
# assets, without the stack image underneath. In a buildpack image that is
# /workspace (the app) plus /layers (what the buildpacks installed for run
# time), so that is what gets compressed and measured here. Heroku warns above
# 300 MB and refuses a slug above 500 MB.
#
# Prints Markdown on stdout (the workflow appends it to the job summary) and
# GitHub annotations on stderr. Exits 1 at the hard limit.
require 'open3'

SOFT_LIMIT_MB = 300
HARD_LIMIT_MB = 500
MEGABYTE = 1024.0 * 1024

def capture(*command)
  out, status = Open3.capture2(*command)
  abort("#{command.first(3).join(' ')} failed") unless status.success?
  out.strip
end

def megabytes(bytes)
  (bytes.to_i / MEGABYTE).round(1)
end

image, builder = ARGV
abort('usage: size_report.rb <image> <builder>') unless image && builder

in_image = ->(script) { capture('docker', 'run', '--rm', '--entrypoint', 'bash', image, '-c', script) }
run_image = capture('docker', 'image', 'inspect', '--format',
                    '{{ index .Config.Labels "io.buildpacks.lifecycle.metadata" }}', image)[/"reference":"([^"]+)"/, 1]
digest = lambda do |name|
  capture('docker', 'image', 'inspect', '--format', '{{ if .RepoDigests }}{{ index .RepoDigests 0 }}{{ end }}', name)
end

image_mb = megabytes(capture('docker', 'image', 'inspect', '--format', '{{ .Size }}', image))
slug_mb = megabytes(in_image.call('tar -czf - -C / workspace layers 2>/dev/null | wc -c'))
parts = in_image.call('du -sm /workspace/* /workspace/.[!.]* /layers/*/* 2>/dev/null | sort -rn | head -12')

puts '## Heroku build size'
puts
puts '| | |'
puts '|---|---|'
puts "| Slug equivalent (app and buildpack layers, gzipped) | **#{slug_mb} MB** of #{HARD_LIMIT_MB} MB |"
puts "| Whole image, with the stack image, uncompressed | #{image_mb} MB |"
puts "| Builder | `#{digest.call(builder).then { |d| d.empty? ? builder : d }}` |"
puts "| Run image digest | `#{run_image || 'unknown'}` |"
puts
puts 'Largest parts, uncompressed (MB):'
puts
puts '```'
puts parts
puts '```'

if slug_mb >= HARD_LIMIT_MB
  warn "::error::The slug equivalent is #{slug_mb} MB; Heroku refuses slugs above #{HARD_LIMIT_MB} MB."
  exit 1
elsif slug_mb >= SOFT_LIMIT_MB
  warn "::warning::The slug equivalent is #{slug_mb} MB. Heroku warns above #{SOFT_LIMIT_MB} MB and refuses " \
       "above #{HARD_LIMIT_MB} MB; add a .slugignore or trim dependencies."
else
  warn "::notice::Slug equivalent #{slug_mb} MB (Heroku warns at #{SOFT_LIMIT_MB} MB, refuses at #{HARD_LIMIT_MB} MB)."
end
