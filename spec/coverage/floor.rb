# frozen_string_literal: true

# The coverage floor: the merged CI result (both RSpec legs together) may not
# fall below these numbers. Applied ONLY by bin/coverage-collate, which the
# aggregate "RSpec" job in .github/workflows/ci.yml runs after both legs
# passed. A single leg, or a local run of a few spec files, never checks it.
#
# RULE: these numbers are raised, never lowered. When a change adds specs and
# the merged result goes up, raise the floor to just under the new result in
# the same pull request. When a change makes the result drop below the floor,
# the fix is more specs (or deleting dead code), not a smaller number here.
# See .claude/skills/test/SKILL.md.
module CoverageFloor
  # Whole-app minimums, in percent. Set just under the merged CI result so
  # ordinary noise (a line that only runs on some CI runs) cannot fail a build.
  OVERALL = { line: 0, branch: 0 }.freeze

  # Files where an untested line is a production risk on its own: sign-in and
  # ownership checks, spot location privacy, moderation and blocking, Skipper's
  # cost caps, outbound email and push. Each has its own minimum, so a drop in
  # one of them cannot hide behind a high whole-app number.
  CRITICAL_FILES = {}.freeze

  # `config` is the SimpleCov configuration (the receiver of a
  # `SimpleCov.collate ... do` block).
  def self.apply(config)
    OVERALL.each { |criterion, percent| config.coverage(criterion) { minimum percent } }
    CRITICAL_FILES.each do |path, minimums|
      minimums.each do |criterion, percent|
        config.coverage(criterion) { minimum percent, per: path }
      end
    end
  end
end
