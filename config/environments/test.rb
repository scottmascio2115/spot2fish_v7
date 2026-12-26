# frozen_string_literal: true

# The test environment is used exclusively to run your application's
# test suite. You never need to work with it otherwise. Remember that
# your test database is "scratch space" for the test suite and is wiped
# and recreated between test runs. Don't rely on the data there!

Rails.application.configure do
  # Settings specified here will take precedence over those in config/application.rb.

  # Cloudflare Turnstile verifies live against Cloudflare's API, and its keys
  # live in committed credentials. Force it OFF in tests, whatever the keys in
  # the shell or the credentials (a blank TURNSTILE_* variable now falls back to
  # the credentials, so blanking them no longer works), so specs neither hit the
  # network nor render the widget. TurnstileVerifier.configured? reads this
  # switch; specs that exercise the real lookup stub it to false.
  config.x.turnstile_disabled = true

  # While tests run files are not watched, reloading is not necessary.
  config.enable_reloading = false

  # Eager loading loads your entire application. When running a single test locally,
  # this is usually not necessary, and can slow down your test suite. However, it's
  # recommended that you enable it in continuous integration systems to ensure eager
  # loading is working properly before deploying your code.
  config.eager_load = ENV['CI'].present?

  config.eager_load_routes = true

  # Configure public file server for tests with cache-control for performance.
  config.public_file_server.headers = { 'cache-control' => 'public, max-age=3600' }

  # Show full error reports.
  config.consider_all_requests_local = true
  config.cache_store = :null_store

  # Render exception templates for rescuable exceptions and raise for other exceptions.
  config.action_dispatch.show_exceptions = :rescuable

  # Disable request forgery protection in test environment.
  config.action_controller.allow_forgery_protection = false

  # Store uploaded files on the local file system in a temporary directory.
  config.active_storage.service = :test
  # As in production: the default (:vips, gem not bundled) can make no variant.
  config.active_storage.variant_processor = :mini_magick

  # Tell Action Mailer not to deliver emails to the real world.
  # The :test delivery method accumulates sent emails in the
  # ActionMailer::Base.deliveries array.
  config.action_mailer.delivery_method = :test

  # Set host to be used by links generated in mailer templates.
  config.action_mailer.default_url_options = { host: 'example.com' }

  # A Rails deprecation fails the spec that triggers it, so the next upgrade's
  # removals are found by CI and not in production. RAILS_DEPRECATIONS=stderr
  # prints them instead (useful while working through a framework upgrade).
  config.active_support.deprecation = ENV['RAILS_DEPRECATIONS'] == 'stderr' ? :stderr : :raise

  # Raises error for missing translations.
  # config.i18n.raise_on_missing_translations = true

  # Annotate rendered view with file names.
  # config.action_view.annotate_rendered_view_with_filenames = true

  # Raise error when a before_action's only/except options reference missing actions.
  config.action_controller.raise_on_missing_callback_actions = true

  # Switches the app reads instead of asking which environment it is in
  # (Spot2fish/RailsEnvTest). Both default to on everywhere else; the
  # end-to-end boot below turns them back on.
  #   engagement_mail      ApplicationRecord.engagement_mail_enabled?
  #   public_http_caching  BasePublicController.http_caching_enabled
  real_backends = ENV['E2E_REAL_BACKENDS'] == '1'
  config.x.engagement_mail = real_backends
  config.x.public_http_caching = real_backends

  # NwsForecast talks to a host nothing answers: its specs stub it with WebMock
  # (spec/support/nws_stub.rb), and an unstubbed call fails fast instead of
  # reaching api.weather.gov.
  config.x.nws_base_url = 'https://nws.example.test'

  # --- End-to-end boot (Playwright journeys, e2e/journeys.spec.ts) -----------
  # The CI `e2e` job starts this environment with E2E_REAL_BACKENDS=1 so the
  # browser suite exercises the same moving parts as a deploy, not the test
  # doubles RSpec uses: jobs go through Solid Queue (run inside Puma, see
  # config/puma.rb), Action Cable and the cache go through Redis (so Rack::Attack
  # throttles for real), mail leaves over SMTP, CSRF protection is on, errors
  # render the public pages, and the public pages send their cache headers.
  # Everything that would leave the machine points at the local stub server
  # (e2e/support/stubs.mjs) instead: Azure OpenAI and Content Safety via their
  # usual `azure_url` / `content_safety_*` variables, Nominatim and SMTP here.
  # Never set outside that job: RSpec relies on the defaults above.
  if real_backends
    require_relative '../../lib/redis_config'

    config.x.e2e_real_backends = true
    # Several journeys run at once: tag each line so one request can be read
    # out of the interleaved log when a run fails.
    config.log_tags = [:request_id]
    config.active_job.queue_adapter = :solid_queue
    config.cache_store = :redis_cache_store, RedisConfig.cache_options
    config.action_controller.perform_caching = true
    config.action_controller.allow_forgery_protection = true
    config.consider_all_requests_local = false
    config.action_dispatch.show_exceptions = :all

    config.action_mailer.delivery_method = :smtp
    config.action_mailer.raise_delivery_errors = true
    config.action_mailer.smtp_settings = {
      address: '127.0.0.1', port: ENV.fetch('E2E_SMTP_PORT', 4025).to_i, enable_starttls_auto: false
    }
    config.action_mailer.default_url_options = { host: '127.0.0.1', port: ENV.fetch('PORT', 3000).to_i }

    # NWS (NwsForecast) at the stub server's root, so the forecast URL its
    # points answer names passes the client's same-host and /gridpoints/ checks.
    config.x.nws_base_url = "http://127.0.0.1:#{ENV.fetch('E2E_STUB_PORT', 4010)}"

    # Query count per request, as a response header, for the performance gate
    # (e2e/gates/performance.spec.ts).
    require_relative '../../e2e/support/request_stats'
    config.middleware.use E2eRequestStats

    config.after_initialize do
      # The Nominatim lookup only speaks HTTPS; the local stub is plain HTTP.
      Geocoder::Lookup.get(:nominatim).class.prepend(Module.new { def supported_protocols = %i[http https] })
      Geocoder.configure(use_https: false, nominatim: { host: "127.0.0.1:#{ENV.fetch('E2E_STUB_PORT', 4010)}" })
    end
  end
end
