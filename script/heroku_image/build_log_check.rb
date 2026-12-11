#!/usr/bin/env ruby
# frozen_string_literal: true

# Reads the output of `pack build` with Heroku's builder and fails on what a
# person watching a deploy would stop at, for .github/workflows/heroku-build.yml.
#
#   ruby script/heroku_image/build_log_check.rb <build log>
#
# A failed build already fails the job. This covers the builds that succeed
# while telling you something is wrong:
#
#   * anything the buildpacks themselves flag. Heroku's buildpacks start those
#     lines with `!` (an unsupported or end-of-life Ruby or Node.js, a lockfile
#     the buildpack had to work around, a skipped step). Every one fails the
#     check unless it is in ALLOWED below, with the reason it is harmless.
#   * a build that did not do what a deploy needs: the buildpacks in
#     project.toml in that order, the Ruby in .ruby-version, a Node.js inside
#     package.json's `engines` range, yarn held to the lockfile, and
#     `rake assets:precompile` actually run. (What ended up in the image is
#     checked by running it: script/runtime_smoke/heroku_image_stage.rb.)
#
# Warnings printed by the tools the build runs (yarn, Node.js, Sass) are not
# buildpack warnings and do not fail a Heroku build; they are counted and
# listed so they stay visible.
ROOT = File.expand_path('../..', __dir__)

# Buildpack `!` lines that are expected. Keep each entry narrow.
ALLOWED = [
  # The Ruby buildpack asks the Node.js buildpack to keep devDependencies
  # installed (the asset build needs them); the Node.js buildpack notes that
  # the request uses a mechanism it may change. Internal to the buildpacks.
  /Experimental configuration `node_build_scripts\.metadata\.skip_pruning` was added to the buildplan/
].freeze

TOOL_WARNING = /\bwarning\b|DeprecationWarning|\bdeprecat/i

path = ARGV.fetch(0) { abort('usage: build_log_check.rb <build log>') }
# pack colours its output; strip the escape codes before matching.
lines = File.readlines(path, chomp: true).map { |line| line.gsub(/\e\[[\d;]*[A-Za-z]/, '') }
log = lines.join("\n")
failures = []

expect = lambda do |description, ok|
  puts "  #{ok ? 'ok  ' : 'FAIL'} #{description}"
  failures << description unless ok
end

puts '== The build did what a deploy needs'
expect.call('the build finished and exported an image', log.include?('Successfully built image'))

declared = File.read(File.join(ROOT, 'project.toml')).scan(/^id = "([^"]+)"/).flatten
detected = lines.drop_while { |l| !l.include?('===> DETECTING') }.drop(1)
                .take_while { |l| !l.include?('===>') }.filter_map { |l| l[%r{\A(heroku/\S+)\s}, 1] }
expect.call("buildpacks ran in project.toml's order (#{declared.join(', ')}; ran #{detected.join(', ')})",
            declared.any? && detected == declared)

ruby_version = File.read(File.join(ROOT, '.ruby-version')).strip
expect.call("Ruby #{ruby_version} from .ruby-version was installed", log.include?("Ruby version `#{ruby_version}`"))

node = log[/Resolved Node\.js version: `([\d.]+)`/, 1]
node_major = node.to_s.to_i
engines = File.read(File.join(ROOT, 'package.json'))[/"node":\s*"([^"]+)"/, 1].to_s
low = engines[/>=\s*(\d+)/, 1]&.to_i
high = engines[/<\s*(\d+)/, 1]&.to_i
in_range = node && (low.nil? || node_major >= low) && (high.nil? || node_major < high)
expect.call("Node.js #{node || '(none)'} is inside package.json engines `#{engines}`", in_range)
ci_node = File.read(File.join(ROOT, '.node-version')).strip
if node && node_major.to_s != ci_node.split('.').first
  puts "::notice::Heroku's Node.js buildpack resolved Node.js #{node} from package.json engines `#{engines}`; " \
       "the other workflows use Node.js #{ci_node} from .node-version. The assets in this image were built " \
       "and served with #{node}."
end

expect.call('yarn installed from the lockfile as it is (--frozen-lockfile)', log.include?('--frozen-lockfile'))
expect.call('rake assets:precompile ran', log.match?(/Running `rake assets:precompile\b/))

puts "\n== Nothing was flagged by the buildpacks"
flagged = lines.grep(/\A\s*!\s*\S/)
unexpected = flagged.reject { |line| ALLOWED.any? { |pattern| line.match?(pattern) } }
(flagged - unexpected).each { |line| puts "  allowed: #{line.strip[0, 160]}" }
unexpected.each { |line| puts "::error::Buildpack warning: #{line.strip[0, 300]}" }
expect.call("no unexpected buildpack warning (#{unexpected.size} found, #{flagged.size - unexpected.size} allowed)",
            unexpected.empty?)

tool_warnings = (lines - flagged).grep(TOOL_WARNING).map { |line| line.strip.sub(/\(node:\d+\)/, '(node)')[0, 200] }
if tool_warnings.any?
  puts "\n== Tool warnings (#{tool_warnings.size}, shown for information; these do not fail a Heroku build)"
  tool_warnings.tally.each { |line, count| puts "  #{count}x #{line}" }
end

if failures.any?
  warn "\nFAILED: #{failures.join('; ')}"
  exit 1
end
puts "\nBuild log check passed"
