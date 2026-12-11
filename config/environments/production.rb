require "active_support/core_ext/integer/time"
require_relative "../../lib/allowed_hosts"

Rails.application.configure do
  # Settings specified here will take precedence over those in config/application.rb.

  # Code is not reloaded between requests.
  config.enable_reloading = false

  # Eager load code on boot for better performance and memory savings (ignored by Rake tasks).
  config.eager_load = true

  # Full error reports are disabled.
  config.consider_all_requests_local = false

  # Turn on fragment caching in view templates.
  config.action_controller.perform_caching = true

  # Cache assets for far-future expiry since they are all digest stamped.
  config.public_file_server.headers = { "cache-control" => "public, max-age=#{1.year.to_i}" }

  # Enable serving of images, stylesheets, and JavaScripts from an asset server.
  # config.asset_host = "http://assets.example.com"

  # Store uploaded files in Azure Blob Storage (see config/storage.yml). Local disk is
  # unsafe on Heroku — its filesystem is ephemeral and wipes uploads on deploy/restart.
  config.active_storage.service = :microsoft

  # The Heroku stack ships ImageMagick (with libheif) but not libvips, so process
  # variants (e.g. HEIC->JPEG transcoding for display) with mini_magick.
  config.active_storage.variant_processor = :mini_magick

  # Do not set assume_ssl: it overwrites X-Forwarded-Proto, so force_ssl below
  # never sees a plain-HTTP request and never redirects it. Heroku's router sets
  # X-Forwarded-Proto correctly, which is all force_ssl needs.

  # Force all access to the app over SSL, use Strict-Transport-Security, and use secure cookies.
  config.force_ssl = true

  # Skip http-to-https redirect for the default health check endpoint.
  config.ssl_options = { redirect: { exclude: ->(request) { request.path == "/up" } } }

  # Log to STDOUT with the current request id as a default log tag.
  config.log_tags = [ :request_id ]
  config.logger   = ActiveSupport::TaggedLogging.logger(STDOUT)

  # Change to "debug" to log everything (including potentially personally-identifiable information!)
  config.log_level = ENV.fetch("RAILS_LOG_LEVEL", "info")

  # Prevent health checks from clogging up the logs.
  config.silence_healthcheck_path = "/up"

  # Don't log any deprecations.
  config.active_support.report_deprecations = false

  # Use Redis so the cache (and Rack::Attack's throttle counters that ride on it)
  # is shared across dynos/processes — an in-process store would let each dyno
  # keep its own counts, defeating the global AI rate limit.
  redis_url = ENV.fetch('REDIS_URL', 'redis://localhost:6379/1')
  cache_options = { url: redis_url }
  # Heroku Redis serves TLS (rediss://) with a self-signed cert chain, so skip
  # peer verification or the cache (and the Rack::Attack counters riding on it)
  # silently fail to connect.
  cache_options[:ssl_params] = { verify_mode: OpenSSL::SSL::VERIFY_NONE } if redis_url.start_with?('rediss://')
  # The store swallows Redis errors and behaves like an empty cache, which also
  # switches the Rack::Attack throttles off. Report that to Sentry (rate-limited)
  # instead of only logging it. See lib/cache_error_reporter.rb. The constant is
  # resolved when an error happens, long after boot.
  cache_options[:error_handler] = lambda do |method:, returning:, exception:|
    CacheErrorReporter.call(method: method, returning: returning, exception: exception)
  end
  config.cache_store = :redis_cache_store, cache_options

  # Durable Active Job backend: Solid Queue, with its tables in the primary
  # database (single-database setup, so no `config.solid_queue.connects_to`).
  # Queued jobs live in Postgres and survive dyno restarts and deploys.
  #
  # The queue is run by a supervisor inside the web process: config/puma.rb
  # starts it by default in production, with nothing to set.
  #
  # ACTIVE_JOB_QUEUE_ADAPTER is the no-deploy rollback lever: set it to `async`
  # to go back to in-process, non-durable execution.
  config.active_job.queue_adapter = ENV.fetch('ACTIVE_JOB_QUEUE_ADAPTER', 'solid_queue').to_sym

  # Ignore bad email addresses and do not raise email delivery errors.
  # Set this to true and configure the email server for immediate delivery to raise delivery errors.
  # config.action_mailer.raise_delivery_errors = false

  # Don't care if the mailer can't send.
  config.action_mailer.raise_delivery_errors = false

  config.action_mailer.perform_caching = false

  config.action_mailer.perform_deliveries = true
  config.action_mailer.raise_delivery_errors = true
  config.action_mailer.default_options = { from: 'scott@spot2fish.com' }

  config.action_mailer.delivery_method = :smtp
  config.action_mailer.smtp_settings = {
    address: 'smtp.gmail.com',
    port: 587,
    domain: 'gmail.com',
    user_name: 'scott@spot2fish.com',
    # SMTP_PASSWORD is the preferred name; `password` is the legacy variable and
    # still works so existing deploys keep sending mail.
    password: ENV['SMTP_PASSWORD'] || ENV['password'],
    authentication: 'plain',
    enable_starttls_auto: true
  }

  # Host for URLs generated in mail (Devise reset links, *_url helpers). Set
  # APP_HOST to the public hostname; without it this stays on the Heroku app
  # hostname it has always used.
  config.action_mailer.default_url_options = {
    host: ENV.fetch('APP_HOST', 'integration-spot2fish-61f44ccc9b1c.herokuapp.com')
  }

  # Specify outgoing SMTP server. Remember to add smtp/* credentials via rails credentials:edit.
  # config.action_mailer.smtp_settings = {
  #   user_name: Rails.application.credentials.dig(:smtp, :user_name),
  #   password: Rails.application.credentials.dig(:smtp, :password),
  #   address: "smtp.example.com",
  #   port: 587,
  #   authentication: :plain
  # }

  # Enable locale fallbacks for I18n (makes lookups for any locale fall back to
  # the I18n.default_locale when a translation cannot be found).
  config.i18n.fallbacks = true

  # Do not dump schema after migrations.
  config.active_record.dump_schema_after_migration = false

  # Only use :id for inspections in production.
  config.active_record.attributes_for_inspect = [ :id ]

  # Host authorization (protects generated URLs in emails and redirects from a
  # forged `Host` header). Off until ALLOWED_HOSTS is set: with the variable
  # unset `config.hosts` stays empty and the app answers any host, as it always
  # has. Set it to a comma-separated list of every hostname the app is reached
  # by, e.g. "www.example.com,example.com,my-app-123.herokuapp.com"; requests
  # for any other host then get a 403. Unset it to roll back. The health check
  # path is exempt. Parsing lives in lib/allowed_hosts.rb.
  allowed_hosts = AllowedHosts.from_env
  if allowed_hosts.any?
    config.hosts.concat(allowed_hosts)
    config.host_authorization = { exclude: AllowedHosts::EXCLUDE }
  end
end
