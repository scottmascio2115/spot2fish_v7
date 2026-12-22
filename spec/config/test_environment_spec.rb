# frozen_string_literal: true

require 'rails_helper'

# config/environments/test.rb holds the switches the whole suite relies on:
# Rails deprecations raise, Turnstile is forced off, mail, cache and storage
# are test doubles, and E2E_REAL_BACKENDS=1 turns the same environment into
# the real-backend boot the Playwright journeys run against. If an edit
# dropped one of them, every other spec would stay green while checking less.
#
# The switches read environment variables, so this file boots `test` in a
# child process (spec/support/boot_probe.rb) with a controlled environment and
# pins today's values. Three boots for the whole file, each memoized: the
# stderr-deprecations variant shares the default-ports e2e boot. None writes to
# the database, starts Puma or connects to Redis or SMTP (the cache store and
# the SMTP settings are lazy). The last two groups run in this process: they
# describe the spec harness itself.
RSpec.describe 'config/environments/test.rb' do
  unset = %w[RAILS_DEPRECATIONS E2E_REAL_BACKENDS E2E_SMTP_PORT E2E_STUB_PORT PORT CI
             TURNSTILE_SITE_KEY TURNSTILE_SECRET_KEY]

  variants = {
    default: { 'TURNSTILE_SITE_KEY' => 'from-shell', 'TURNSTILE_SECRET_KEY' => 'from-shell' },
    e2e: { 'E2E_REAL_BACKENDS' => '1', 'E2E_SMTP_PORT' => '4999', 'PORT' => '3999', 'E2E_STUB_PORT' => '4998',
           'CI' => '1' },
    e2e_default_ports: { 'E2E_REAL_BACKENDS' => '1', 'RAILS_DEPRECATIONS' => 'stderr' }
  }

  # Every value is reduced to JSON-safe strings, numbers and booleans in the
  # child.
  script = <<~RUBY
    config = Rails.application.config
    smtp = ActionMailer::Base.smtp_settings
    # Rails.deprecator is Rails.application.deprecators[:railties]; Rails 8.1
    # registers no :rails key.
    deprecation_raised =
      begin
        Rails.deprecator.warn('probe')
        false
      rescue ActiveSupport::DeprecationException
        true
      end

    {
      'deprecation' => config.active_support.deprecation.to_s,
      'deprecation_raised' => deprecation_raised,
      'turnstile_site_key_env' => ENV.fetch('TURNSTILE_SITE_KEY', nil),
      'turnstile_secret_key_env' => ENV.fetch('TURNSTILE_SECRET_KEY', nil),
      'turnstile_site_key_blank' => TurnstileVerifier.site_key.blank?,
      'turnstile_configured' => TurnstileVerifier.configured?,
      'cache_store' => Rails.cache.class.name,
      'queue_adapter' => config.active_job.queue_adapter.to_s,
      'perform_caching' => config.action_controller.perform_caching,
      'delivery_method' => ActionMailer::Base.delivery_method.to_s,
      'raise_delivery_errors' => ActionMailer::Base.raise_delivery_errors,
      'mail_url_options' => ActionMailer::Base.default_url_options,
      'smtp_address' => smtp[:address],
      'smtp_port' => smtp[:port],
      'smtp_starttls' => smtp[:enable_starttls_auto],
      'storage_service' => config.active_storage.service.to_s,
      'allow_forgery_protection' => config.action_controller.allow_forgery_protection,
      'consider_all_requests_local' => config.consider_all_requests_local,
      'show_exceptions' => config.action_dispatch.show_exceptions.to_s,
      'engagement_mail' => config.x.engagement_mail,
      'public_http_caching' => config.x.public_http_caching,
      'e2e_real_backends' => config.x.e2e_real_backends,
      'nws_base_url' => config.x.nws_base_url,
      'raise_on_missing_callback_actions' => config.action_controller.raise_on_missing_callback_actions,
      'eager_load' => config.eager_load,
      'log_tags' => Array(config.log_tags).map(&:to_s),
      'middleware' => Rails.application.middleware.map(&:name),
      'geocoder_use_https' => Geocoder.config[:use_https],
      'geocoder_nominatim_host' => Geocoder.config[:nominatim]&.[](:host)
    }
  RUBY

  boots = {}
  define_method(:boot) do |variant|
    boots[variant] ||= BootProbe.read(rails_env: 'test', script:, unset:, env: variants.fetch(variant))
  end

  it 'raises on Rails deprecations unless RAILS_DEPRECATIONS=stderr' do
    expect(boot(:default)).to include('deprecation' => 'raise', 'deprecation_raised' => true)
    expect(boot(:e2e_default_ports)).to include('deprecation' => 'stderr', 'deprecation_raised' => false)
  end

  it 'forces Turnstile off, overriding keys from the shell' do
    expect(boot(:default)).to include(
      'turnstile_site_key_env' => '',
      'turnstile_secret_key_env' => '',
      'turnstile_site_key_blank' => true,
      'turnstile_configured' => false
    )
  end

  it 'uses test doubles for mail, cache, storage and outside services by default' do
    settings = boot(:default)
    expect(settings).to include(
      'cache_store' => 'ActiveSupport::Cache::NullStore',
      'delivery_method' => 'test',
      'mail_url_options' => { 'host' => 'example.com' },
      'storage_service' => 'test',
      'allow_forgery_protection' => false,
      'consider_all_requests_local' => true,
      'show_exceptions' => 'rescuable',
      'engagement_mail' => false,
      'public_http_caching' => false,
      'nws_base_url' => 'https://nws.example.test',
      'raise_on_missing_callback_actions' => true,
      'eager_load' => false
    )
    expect(settings['e2e_real_backends']).not_to be(true)
  end

  # QA (S2F-121): the e2e-only pieces must stay inside the E2E_REAL_BACKENDS
  # branch. Moved out of it, they would turn RSpec's doubles back into real
  # backends (Solid Queue, the stub Nominatim host, request-stats headers).
  it 'keeps the e2e-only backends, middleware and Geocoder stub out of the default boot' do
    settings = boot(:default)
    expect(settings['middleware']).not_to include('E2eRequestStats')
    expect(settings['queue_adapter']).not_to eq('solid_queue')
    expect(settings['perform_caching']).not_to be(true)
    expect(settings['log_tags']).to eq([])
    expect(settings['geocoder_nominatim_host']).to be_nil
  end

  it 'switches to Solid Queue, Redis, SMTP and the local stubs when E2E_REAL_BACKENDS=1' do
    settings = boot(:e2e)
    expect(settings).to include(
      'queue_adapter' => 'solid_queue',
      'cache_store' => 'ActiveSupport::Cache::RedisCacheStore',
      'perform_caching' => true,
      'allow_forgery_protection' => true,
      'consider_all_requests_local' => false,
      'show_exceptions' => 'all',
      'delivery_method' => 'smtp',
      'smtp_address' => '127.0.0.1',
      'smtp_port' => 4999,
      'smtp_starttls' => false,
      'raise_delivery_errors' => true,
      'mail_url_options' => { 'host' => '127.0.0.1', 'port' => 3999 },
      'nws_base_url' => 'http://127.0.0.1:4998',
      'engagement_mail' => true,
      'public_http_caching' => true,
      'e2e_real_backends' => true,
      'log_tags' => ['request_id'],
      'geocoder_use_https' => false,
      'geocoder_nominatim_host' => '127.0.0.1:4998',
      'eager_load' => true
    )
    expect(settings['middleware']).to include('E2eRequestStats')
  end

  it 'falls back to the default e2e ports' do
    expect(boot(:e2e_default_ports)).to include(
      'smtp_port' => 4025,
      'mail_url_options' => { 'host' => '127.0.0.1', 'port' => 3000 },
      'nws_base_url' => 'http://127.0.0.1:4010',
      'geocoder_nominatim_host' => '127.0.0.1:4010',
      'eager_load' => false
    )
  end

  # The spec/support/active_job.rb contract: typed groups get
  # ActiveJob::TestHelper (have_enqueued_job, perform_enqueued_jobs) from
  # rspec-rails, and untyped groups opt in with the :active_job tag. The
  # adapter alone cannot tell the tag apart (Rails 8.1 already defaults the
  # test environment to :test), so each example also checks the helper is in.
  describe 'records jobs on the :test adapter in typed and :active_job-tagged specs' do
    context 'in a typed example group', type: :job do
      it 'uses the test adapter with ActiveJob::TestHelper' do
        expect(self).to be_a(ActiveJob::TestHelper)
        expect(ActiveJob::Base.queue_adapter).to be_a(ActiveJob::QueueAdapters::TestAdapter)
      end
    end

    context 'in an untyped group tagged :active_job', :active_job do
      it 'uses the test adapter with ActiveJob::TestHelper' do
        expect(self).to be_a(ActiveJob::TestHelper)
        expect(ActiveJob::Base.queue_adapter).to be_a(ActiveJob::QueueAdapters::TestAdapter)
      end
    end
  end

  # config/initializers/abraham.rb turns the tour on; only the system-spec hook
  # (spec/support/onboarding_tour.rb) turns it off.
  it 'leaves the onboarding tour on outside system specs' do
    expect(Rails.configuration.x.onboarding_tour_enabled).to be(true)
  end
end
