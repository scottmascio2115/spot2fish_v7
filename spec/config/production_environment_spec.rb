# frozen_string_literal: true

require 'rails_helper'
require 'digest'

# config/environments/production.rb is only ever loaded by a production boot,
# so no other spec reads what it sets, and SimpleCov does not measure it. A
# careless edit there (a merge, a Rails app:update) could send every Devise
# link to the wrong host, silence mail failures, drop the JSON logs that
# docs/operations.md alarms read, move jobs off Solid Queue or turn off HTTPS
# with every other spec still green. This file boots the app in production
# mode in a child process (spec/support/boot_probe.rb) and pins today's values.
#
# Three boots for the whole file, never one per example: each eager-loads the
# app. Only obviously fake values are passed in.
RSpec.describe 'config/environments/production.rb' do
  optional = %w[APP_HOST SMTP_PASSWORD password LOG_FORMAT RAILS_LOG_LEVEL ACTIVE_JOB_QUEUE_ADAPTER ALLOWED_HOSTS
                SENTRY_DSN TURNSTILE_SITE_KEY TURNSTILE_SECRET_KEY E2E_REAL_BACKENDS CI]

  # The placeholders the CI "Production boot" job uses (.github/workflows/ci.yml).
  placeholders = {
    'SECRET_KEY_BASE_DUMMY' => '1',
    'AZURE_STORAGE_ACCOUNT_NAME' => 'placeholder',
    'AZURE_STORAGE_ACCESS_KEY' => 'cGxhY2Vob2xkZXI='
  }

  variants = {
    default: {},
    overrides: {
      'APP_HOST' => 'mail.example.test',
      'SMTP_PASSWORD' => 'probe-smtp-password',
      'password' => 'probe-legacy-password',
      'LOG_FORMAT' => 'plain',
      'RAILS_LOG_LEVEL' => 'debug',
      'ACTIVE_JOB_QUEUE_ADAPTER' => 'async',
      'ALLOWED_HOSTS' => 'www.example.test, .example.test',
      'TURNSTILE_SECRET_KEY' => 'probe-turnstile-secret'
    },
    legacy_password: { 'password' => 'probe-legacy-password' }
  }

  # Every value is reduced to JSON-safe strings, numbers and booleans in the
  # child; lambdas are called on mock requests. Nothing here writes to the
  # database.
  script = <<~RUBY
    config = Rails.application.config
    request = ->(path) { ActionDispatch::Request.new(Rack::MockRequest.env_for(path)) }
    ssl_exclude = config.ssl_options.dig(:redirect, :exclude)
    host_exclude = config.host_authorization && config.host_authorization[:exclude]
    smtp = ActionMailer::Base.smtp_settings
    dev_login_route =
      begin
        Rails.application.routes.recognize_path('/dev/login', method: :post)
        'recognized'
      rescue StandardError => e
        e.class.name
      end

    {
      'mail_host' => ActionMailer::Base.default_url_options[:host],
      'delivery_method' => ActionMailer::Base.delivery_method.to_s,
      'perform_deliveries' => ActionMailer::Base.perform_deliveries,
      'raise_delivery_errors' => ActionMailer::Base.raise_delivery_errors,
      'mail_from' => ActionMailer::Base.default_params[:from],
      'smtp_address' => smtp[:address],
      'smtp_port' => smtp[:port],
      'smtp_authentication' => smtp[:authentication].to_s,
      'smtp_starttls' => smtp[:enable_starttls_auto],
      'smtp_password' => smtp[:password],
      'structured_log' => config.x.structured_log,
      'log_formatter' => Rails.logger.broadcasts.first.formatter.class.name,
      'log_tags' => Array(config.log_tags).map(&:to_s),
      'middleware' => Rails.application.middleware.map(&:name),
      'config_log_level' => config.log_level.to_s,
      'logger_level' => Rails.logger.level,
      'cache_store' => Rails.cache.class.name,
      'queue_adapter' => config.active_job.queue_adapter.to_s,
      'storage_service' => config.active_storage.service.to_s,
      'variant_processor' => config.active_storage.variant_processor.to_s,
      'force_ssl' => config.force_ssl,
      'assume_ssl' => config.assume_ssl,
      'ssl_exclude' => %w[/up /up/ready /feed].index_with { |path| ssl_exclude.call(request.(path)) },
      'hosts' => config.hosts.map(&:to_s),
      'host_exclude' => host_exclude && %w[/up /feed].index_with { |path| host_exclude.call(request.(path)) },
      'eager_load' => config.eager_load,
      'enable_reloading' => config.enable_reloading,
      'consider_all_requests_local' => config.consider_all_requests_local,
      'report_deprecations' => config.active_support.report_deprecations,
      'attributes_for_inspect' => Array(ActiveRecord::Base.attributes_for_inspect).map(&:to_s),
      'silence_healthcheck_path' => config.silence_healthcheck_path,
      'dev_login_route' => dev_login_route,
      'turnstile_configured' => TurnstileVerifier.configured?
    }
  RUBY

  boots = {}
  define_method(:boot) do |variant|
    boots[variant] ||= BootProbe.read(
      rails_env: 'production', script:, unset: optional,
      env: placeholders.merge(variants.fetch(variant)), test_database_url: true
    )
  end

  describe 'mail' do
    # The fallback is the deployed Heroku app's generated hostname. The
    # repository is public and the gitleaks rule `deployed-hostname` keeps that
    # hostname out of every file but production.rb, so it is pinned here by its
    # shape and its SHA-256: any change to the fallback still fails this example.
    heroku_app_host = /\A[a-z0-9][a-z0-9-]*-[0-9a-f]{12}\.herokuapp\.com\z/
    fallback_host_sha256 = '2623b669c6fb0cff1243a60f0e8e23163cb52c5e4462c6aea7a342526c366772'

    it 'builds mail links on APP_HOST, else the Heroku fallback host' do
      fallback = boot(:default)['mail_host']
      expect(fallback).to match(heroku_app_host)
      expect(Digest::SHA256.hexdigest(fallback)).to eq(fallback_host_sha256)
      expect(boot(:overrides)['mail_host']).to eq('mail.example.test')
    end

    it 'delivers mail over SMTP and raises delivery errors' do
      expect(boot(:default)).to include(
        'delivery_method' => 'smtp',
        'perform_deliveries' => true,
        'raise_delivery_errors' => true,
        'mail_from' => 'scott@spot2fish.com',
        'smtp_address' => 'smtp.gmail.com',
        'smtp_port' => 587,
        'smtp_authentication' => 'plain',
        'smtp_starttls' => true
      )
    end

    it 'reads the SMTP password from SMTP_PASSWORD, falling back to the legacy password' do
      expect(boot(:overrides)['smtp_password']).to eq('probe-smtp-password')
      expect(boot(:legacy_password)['smtp_password']).to eq('probe-legacy-password')
      expect(boot(:default)['smtp_password']).to be_nil
    end
  end

  describe 'logging' do
    it 'logs one JSON object per line unless LOG_FORMAT=plain' do
      structured = boot(:default)
      expect(structured['structured_log']).to be(true)
      expect(structured['log_formatter']).to eq('StructuredLog::Formatter')
      expect(structured['middleware']).to include('StructuredLog::RequestLogger')
      expect(structured['middleware']).not_to include('Rails::Rack::Logger')

      plain = boot(:overrides)
      expect(plain['structured_log']).not_to be(true)
      expect(plain['log_tags']).to eq(['request_id'])
      expect(plain['middleware']).to include('Rails::Rack::Logger')
      expect(plain['middleware']).not_to include('StructuredLog::RequestLogger')
    end

    # QA (S2F-120): LOG_FORMAT=plain is the rollback lever, so it must really
    # stop the JSON formatter, not just the flag and the middleware.
    it 'drops the JSON formatter when LOG_FORMAT=plain' do
      expect(boot(:overrides)['log_formatter']).not_to eq('StructuredLog::Formatter')
      expect(boot(:legacy_password)['log_formatter']).to eq('StructuredLog::Formatter')
    end

    it 'logs at RAILS_LOG_LEVEL, info by default' do
      expect(boot(:default)).to include('config_log_level' => 'info', 'logger_level' => Logger::INFO)
      expect(boot(:overrides)).to include('config_log_level' => 'debug', 'logger_level' => Logger::DEBUG)
    end
  end

  describe 'backends' do
    it 'caches in Redis' do
      expect(boot(:default)['cache_store']).to eq('ActiveSupport::Cache::RedisCacheStore')
    end

    it 'queues jobs on Solid Queue unless ACTIVE_JOB_QUEUE_ADAPTER says otherwise' do
      expect(boot(:default)['queue_adapter']).to eq('solid_queue')
      expect(boot(:overrides)['queue_adapter']).to eq('async')
    end

    it 'stores uploads on Azure and processes variants with mini_magick' do
      expect(boot(:default)).to include('storage_service' => 'microsoft', 'variant_processor' => 'mini_magick')
    end
  end

  describe 'HTTPS and hosts' do
    it 'forces HTTPS except for the /up health check' do
      settings = boot(:default)
      expect(settings['force_ssl']).to be(true)
      expect(settings['assume_ssl']).not_to be(true)
      expect(settings['ssl_exclude']).to eq('/up' => true, '/up/ready' => false, '/feed' => false)
    end

    it 'authorizes hosts only once ALLOWED_HOSTS is set, exempting /up' do
      expect(boot(:default)['hosts']).to be_empty

      restricted = boot(:overrides)
      expect(restricted['hosts']).to include('www.example.test', '.example.test')
      expect(restricted['host_exclude']).to eq('/up' => true, '/feed' => false)
    end
  end

  it 'loads eagerly, hides error details and inspects records by id only' do
    expect(boot(:default)).to include(
      'eager_load' => true,
      'enable_reloading' => false,
      'consider_all_requests_local' => false,
      'report_deprecations' => false,
      'attributes_for_inspect' => ['id'],
      'silence_healthcheck_path' => '/up'
    )
  end

  # S2F-139: config.x.turnstile_disabled is set only by the test environment.
  # Unset, config.x answers an empty (truthy) options object, not nil, so the
  # switch must not read as "disabled" here.
  it 'enforces Turnstile once a secret key is set (the test-only off switch is not set)' do
    expect(boot(:overrides)['turnstile_configured']).to be(true)
  end

  it 'does not mount the dev login route' do
    expect(boot(:default)['dev_login_route']).to eq('ActionController::RoutingError')
  end
end
