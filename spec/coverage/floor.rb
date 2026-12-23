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
  # Merged CI result when last raised: 96.83% of lines, 85.78% of branches.
  OVERALL = { line: 96.4, branch: 85.4 }.freeze

  # Files where an untested line is a production risk on its own: sign-in and
  # ownership checks, spot location privacy, moderation and blocking, Skipper's
  # cost caps, outbound email and push. Each has its own minimum, so a drop in
  # one of them cannot hide behind a high whole-app number. Percentages are the
  # file's merged CI result rounded down to a whole number; a file with no
  # branches has no branch minimum.
  CRITICAL_FILES = {
    # Sign-in, terms, admin gate, account creation
    'app/controllers/application_controller.rb' => { line: 100, branch: 89 },
    'app/controllers/admin/base_controller.rb' => { line: 100, branch: 75 },
    'app/controllers/admin/reports_controller.rb' => { line: 100, branch: 100 },
    'app/controllers/admin/dashboard_controller.rb' => { line: 100, branch: 100 },
    'app/controllers/admin/email_prospects_controller.rb' => { line: 100, branch: 100 },
    'app/controllers/users/registrations_controller.rb' => { line: 100, branch: 94 },
    'app/controllers/users/sessions_controller.rb' => { line: 100, branch: 100 },
    'app/models/concerns/sign_in_lock.rb' => { line: 100, branch: 100 },
    'app/models/user.rb' => { line: 98, branch: 100 },
    'app/services/turnstile_verifier.rb' => { line: 94, branch: 100 },
    'config/initializers/rack_attack.rb' => { line: 100, branch: 96 },

    # Ownership checks on member content
    'app/controllers/api/v1/device_tokens_controller.rb' => { line: 100 },
    'app/controllers/catches_controller.rb' => { line: 100, branch: 91 },
    'app/controllers/comments_controller.rb' => { line: 96, branch: 92 },
    'app/controllers/follows_controller.rb' => { line: 100 },
    'app/controllers/likes_controller.rb' => { line: 100, branch: 100 },
    'app/controllers/posts_controller.rb' => { line: 100, branch: 100 },
    'app/controllers/profiles_controller.rb' => { line: 100, branch: 100 },
    'app/controllers/recasts_controller.rb' => { line: 100, branch: 90 },
    'app/controllers/spot_reports_controller.rb' => { line: 100, branch: 100 },
    'app/controllers/trips_controller.rb' => { line: 100, branch: 75 },
    'app/controllers/trophies_controller.rb' => { line: 100, branch: 100 },
    'app/models/catch.rb' => { line: 100, branch: 66 },
    'app/models/comment.rb' => { line: 100, branch: 100 },
    'app/models/follow.rb' => { line: 100, branch: 100 },
    'app/models/trophy.rb' => { line: 100, branch: 100 },

    # Spot location privacy
    'app/controllers/public_spots_controller.rb' => { line: 100, branch: 66 },
    'app/controllers/sitemap_controller.rb' => { line: 100, branch: 50 },
    'app/controllers/spots_controller.rb' => { line: 100, branch: 94 },
    'app/models/spot.rb' => { line: 100, branch: 95 },
    'app/models/concerns/location_refresh.rb' => { line: 100, branch: 100 },
    'app/services/png_chunk_checksums.rb' => { line: 100, branch: 100 },
    'app/services/public_spot_search.rb' => { line: 100, branch: 100 },
    'app/helpers/spots_helper.rb' => { line: 100, branch: 83 },
    'app/helpers/seo_helper.rb' => { line: 100, branch: 71 },
    'app/services/feed_sources.rb' => { line: 100, branch: 83 },
    'app/services/photo_location_scrubber.rb' => { line: 100, branch: 100 },
    'app/models/concerns/uploaded_image.rb' => { line: 100, branch: 95 },
    'app/jobs/scrub_photo_location_job.rb' => { line: 100, branch: 100 },

    # Moderation and blocking
    'app/controllers/blocks_controller.rb' => { line: 100 },
    'app/controllers/reports_controller.rb' => { line: 100, branch: 100 },
    'app/models/block.rb' => { line: 100, branch: 75 },
    'app/models/concerns/blocking.rb' => { line: 100, branch: 100 },
    'app/models/concerns/photo_moderatable.rb' => { line: 100, branch: 100 },
    'app/models/concerns/reportable.rb' => { line: 100, branch: 100 },
    'app/models/report.rb' => { line: 100 },
    'app/models/spot_report.rb' => { line: 100, branch: 100 },
    'app/jobs/moderate_photo_job.rb' => { line: 100, branch: 88 },
    'app/controllers/discover_controller.rb' => { line: 97, branch: 100 },
    'app/mailers/report_mailer.rb' => { line: 100, branch: 100 },
    'app/services/content_moderation_service.rb' => { line: 100, branch: 83 },

    # Skipper cost caps
    'app/controllers/ai_controller.rb' => { line: 100, branch: 95 },
    'lib/azure_service.rb' => { line: 100, branch: 100 },

    # Fetching a member-supplied URL from inside the network: the SSRF guard (PublicPageFetcher)
    # and the job that calls it
    'app/services/public_page_fetcher.rb' => { line: 100, branch: 100 },
    'app/jobs/unfurl_link_job.rb' => { line: 100, branch: 100 },

    # Outbound push
    'app/jobs/send_push_notification_job.rb' => { line: 100, branch: 100 },
    'app/services/push_notifier.rb' => { line: 100, branch: 100 }
  }.freeze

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
