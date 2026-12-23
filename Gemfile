# frozen_string_literal: true

source 'https://rubygems.org'
git_source(:github) { |repo| "https://github.com/#{repo}.git" }

ruby '3.4.13'

gem 'rails', '~> 8.1.4'

# The original asset pipeline for Rails [https://github.com/rails/sprockets-rails]
gem 'sprockets-rails'

# Use postgresql as the database for Active Record
gem 'pg', '~> 1.1'

# Use the Puma web server [https://github.com/puma/puma]
gem 'puma', '~> 8.2'

# Bundle and transpile JavaScript [https://github.com/rails/jsbundling-rails]
gem 'jsbundling-rails'

# Hotwire's SPA-like page accelerator [https://turbo.hotwired.dev]
gem 'turbo-rails', '~> 2.0'

gem 'kaminari'

# Admin dashboard charts + Postgres-friendly time-series grouping
gem 'chartkick'
gem 'groupdate'

gem 'devise', '~> 5.0'

gem 'httparty'

# Render Skipper's markdown replies as HTML (sanitized in AiHelper)
gem 'redcarpet'

gem 'sentry-rails'
gem 'sentry-ruby'

gem 'rack-attack'

# Honeypot/timing spam trap for bot-prone forms (e.g. signup)
gem 'invisible_captcha'

gem 'activerecord-postgres-earthdistance'

# Reverse-geocode spot coordinates into city/state for human-readable labels
gem 'geocoder'

# Durable, Postgres-backed Active Job backend (production; see config/queue.yml)
gem 'solid_queue', '~> 1.7'

# APNs pushes to the iOS app (token-based auth over HTTP/2)
gem 'apnotic'

# Trackable, per-user onboarding tours (Shepherd.js) [https://github.com/actmd/abraham]
gem 'abraham'

group :development, :test do
  # See https://guides.rubyonrails.org/debugging_rails_applications.html#debugging-with-the-debug-gem
  gem 'debug', platforms: %i[mri mingw x64_mingw]
  gem 'factory_bot_rails'
  # Used by spec/factories, which db/seeds.rb also drives in development
  gem 'faker'
  gem 'pry-rails'
  gem 'rails-controller-testing'
  gem 'rspec-rails', '~> 8.1'
  # N+1 query detection: logs in development, raises in request specs
  # (spec/support/prosopite.rb). pg_query powers its SQL fingerprinting.
  gem 'pg_query'
  gem 'prosopite'
end

gem 'rexml', '>= 3.2.7'

group :development do
  # Use console on exceptions pages [https://github.com/rails/web-console]
  gem 'web-console'

  # Add speed badges [https://github.com/MiniProfiler/rack-mini-profiler]
  # gem "rack-mini-profiler"

  # Speed up commands on slow machines / big apps [https://github.com/rails/spring]
  # gem "spring"
  gem 'rails-routes'

  # Generate the App Store QR code PNG (rake assets:app_store_qr). Only used by
  # the one-time generator task; production reads the committed PNG.
  gem 'rqrcode'
end

group :test do
  # Use system testing [https://guides.rubyonrails.org/testing.html#system-testing]
  gem 'capybara'
  gem 'database_cleaner-active_record', '~> 2.0'
  gem 'rack-test'
  gem 'selenium-webdriver', '>= 4.11'
  gem 'simplecov', require: false
  gem 'webmock'
end

gem 'brakeman', group: %i[development]

gem 'rubocop', require: false
# RuboCop plugins and the ERB linter behind docs/engineering_principles.md.
# Lint tools stay out of the production bundle.
gem 'erb_lint', require: false, group: %i[development test]
gem 'rubocop-capybara', require: false, group: %i[development test]
gem 'rubocop-factory_bot', require: false, group: %i[development test]
gem 'rubocop-performance', require: false, group: %i[development test]
gem 'rubocop-rails', require: false, group: %i[development test]
gem 'rubocop-rspec', require: false, group: %i[development test]

gem 'bundle-audit'

# Hotwire's modest JavaScript framework [https://stimulus.hotwired.dev]
gem 'stimulus-rails'

# Bundle and process CSS [https://github.com/rails/cssbundling-rails]
gem 'cssbundling-rails'

gem 'observer'

# Bundled (not default) gems since Ruby 3.4; required directly by
# lib/tasks/us_fishing_spots.rake (csv), content_moderation_service.rb and
# spec/support/azurite.rb (base64).
gem 'base64'
gem 'csv'

gem 'json', '~> 2.21' # held below 3 until I-071 (json 3 raises on duplicate keys); remove with that card

# Use Redis adapter to run Action Cable in production
gem 'redis', '~> 5.4'

# Use Kredis to get higher-level data types in Redis [https://github.com/rails/kredis]
# gem "kredis"

# Use Active Model has_secure_password [https://guides.rubyonrails.org/active_model_basics.html#securepassword]
# gem "bcrypt", "~> 3.1.7"

# Windows does not include zoneinfo files, so bundle the tzinfo-data gem
gem 'tzinfo-data', platforms: %i[mingw mswin x64_mingw jruby]

# Reduces boot times through caching; required in config/boot.rb
gem 'bootsnap', require: false

# Use Sass to process CSS
# gem "sassc-rails"

# Use Active Storage variants [https://guides.rubyonrails.org/active_storage_overview.html#transforming-images]
# Needed to transcode iPhone HEIC/HEIF uploads to browser-displayable JPEG on
# display. Uses mini_magick (ImageMagick, with libheif) since the Heroku stack
# ships ImageMagick but not libvips — see config.active_storage.variant_processor.
gem 'image_processing', '~> 2.0', '>= 2.0.3'
gem 'mini_magick', '~> 5.1'

# Active Storage backend for Azure Blob Storage (production image hosting; Heroku's
# filesystem is ephemeral, so :local disk loses uploads on every deploy/restart)
gem 'azure-blob', '~> 0.10', require: false
