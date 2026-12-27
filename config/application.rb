# frozen_string_literal: true

require_relative 'boot'
require_relative '../lib/env_number'

require 'rails/all'

# Require the gems listed in Gemfile, including any gems
# you've limited to :test, :development, or :production.
Bundler.require(*Rails.groups)

module Spot2fishClone
  class Application < Rails::Application
    # Initialize configuration defaults for originally generated Rails version.
    config.load_defaults 8.0

    # Browser features a page of this app (or anything framed in it) may use.
    # Location is the only one the app asks for (near-me search, spot picker);
    # photo uploads go through a file input, which this does not govern.
    config.action_dispatch.default_headers['Permissions-Policy'] =
      'geolocation=(self), camera=(), microphone=(), payment=(), usb=(), ' \
      'accelerometer=(), gyroscope=(), magnetometer=(), midi=(), browsing-topics=()'
    config.autoload_paths << Rails.root.join('lib')
    config.eager_load_paths << Rails.root.join('lib')
    # lib/rubocop holds lint cops (tooling that needs the rubocop gem), not app code.
    Rails.autoloaders.main.ignore(Rails.root.join('lib/rubocop'))
    config.autoload_paths += %W[#{Rails.root.join('app/errors')}]

    # Base URL for the hand-written links in mailer views (calls to action, the
    # unsubscribe footer). Follows APP_HOST when it is set; otherwise the
    # canonical site, which is what those links have always pointed at.
    config.x.mailer_site_url = "https://#{ENV.fetch('APP_HOST', 'www.spot2fish.com')}"

    # National Weather Service API, asked by NwsForecast for a spot's forecast
    # (free, keyless). A literal because app/services is not loaded yet;
    # NwsForecast::DEFAULT_BASE_URL mirrors it. The test environment points it
    # at a .test host so no spec can reach NWS.
    config.x.nws_base_url = 'https://api.weather.gov'

    # Solid Queue (production Active Job backend): on SIGTERM give in-flight jobs
    # 15s to finish before they are handed back to the queue. The default 5s
    # would interrupt (and so re-run) a job that is mid-way through an SMTP
    # conversation; the platform sends SIGKILL 30s after SIGTERM, and Puma needs
    # part of that to finish its in-flight requests first.
    # SOLID_QUEUE_SHUTDOWN_TIMEOUT (whole seconds, 0 or more) overrides it; CI
    # uses that to keep its shutdown check short. A value that is not a whole
    # number falls back to 15 with a boot warning (EnvNumber).
    config.solid_queue.shutdown_timeout = EnvNumber.integer(
      ENV.fetch('SOLID_QUEUE_SHUTDOWN_TIMEOUT', nil), name: 'SOLID_QUEUE_SHUTDOWN_TIMEOUT', default: 15, min: 0
    ).seconds

    # Configuration for the application, engines, and railties goes here.
    #
    # These settings can be overridden in specific environments using the files
    # in config/environments, which are processed later.
    #
    # config.time_zone = "Central Time (US & Canada)"
    # config.eager_load_paths << Rails.root.join("extras")
  end
end
