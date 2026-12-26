# frozen_string_literal: true

require 'rails_helper'

# config/environments/development.rb is only loaded by a development boot, so
# no other spec reads what it sets. `bin/dev`, the QA agents' local runs and
# the passwordless dev login rely on it: jobs run in-process unless
# SOLID_QUEUE_IN_DEV is set, mail stays on the machine with errors swallowed,
# uploads go to local disk and POST /dev/login is drawn. A merge or a Rails
# app:update that changed any of that would pass every other spec. This file
# boots the app in development mode in a child process
# (spec/support/boot_probe.rb) and pins today's values.
#
# Two boots for the whole file, never one per example. Both point DATABASE_URL
# at the suite's own test database, so a developer's development database is
# neither needed nor touched; the probe runs no query. perform_caching is not
# read: it follows tmp/caching-dev.txt, which differs from machine to machine.
RSpec.describe 'config/environments/development.rb' do
  # Every value is reduced to JSON-safe strings, booleans and arrays in the
  # child. Prosopite's flags are set in after_initialize, which has run by the
  # time runner code executes. The gem declares rails_logger and
  # prosopite_logger with attr_writer only, so the probe reads back the
  # instance variables those writers set.
  script = <<~RUBY
    config = Rails.application.config
    dev_login =
      begin
        Rails.application.routes.recognize_path('/dev/login', method: :post)
      rescue StandardError => e
        { 'error' => e.class.name }
      end

    {
      'queue_adapter' => config.active_job.queue_adapter.to_s,
      'raise_delivery_errors' => ActionMailer::Base.raise_delivery_errors,
      'mail_url_options' => ActionMailer::Base.default_url_options.transform_keys(&:to_s),
      'preview_paths' => Array(config.action_mailer.preview_paths).map { |path| path.to_s.delete_prefix(Rails.root.to_s + '/') },
      'cache_store' => Rails.cache.class.name,
      'storage_service' => config.active_storage.service.to_s,
      'enable_reloading' => config.enable_reloading,
      'eager_load' => config.eager_load,
      'consider_all_requests_local' => config.consider_all_requests_local,
      'deprecation' => config.active_support.deprecation.to_s,
      'migration_error' => config.active_record.migration_error.to_s,
      'raise_on_missing_callback_actions' => config.action_controller.raise_on_missing_callback_actions,
      'dev_login' => dev_login.transform_keys(&:to_s).transform_values(&:to_s),
      'prosopite_rails_logger' => Prosopite.instance_variable_get(:@rails_logger),
      'prosopite_logger' => Prosopite.instance_variable_get(:@prosopite_logger),
      'variant_processor' => ActiveStorage.variant_processor.to_s,
      'variant_transformer' => ActiveStorage.variant_transformer.to_s
    }
  RUBY

  variants = {
    default: {},
    solid_queue_in_dev: { 'SOLID_QUEUE_IN_DEV' => '1' }
  }

  boots = {}
  define_method(:boot) do |variant|
    boots[variant] ||= BootProbe.read(
      rails_env: 'development', script:, env: variants.fetch(variant),
      unset: %w[SOLID_QUEUE_IN_DEV CI], test_database_url: true
    )
  end

  it 'runs jobs in-process unless SOLID_QUEUE_IN_DEV is set' do
    expect(boot(:default)['queue_adapter']).to eq('async')
    expect(boot(:solid_queue_in_dev)['queue_adapter']).to eq('solid_queue')
  end

  it 'builds mail links for localhost:3000 and swallows delivery errors' do
    observed = boot(:default)

    expect(observed['raise_delivery_errors']).to be(false)
    expect(observed['mail_url_options']).to eq('host' => 'localhost', 'port' => 3000)
    expect(observed['preview_paths']).to include('spec/mailers/previews')
  end

  it 'caches in memory and stores uploads on local disk' do
    expect(boot(:default)).to include('cache_store' => 'ActiveSupport::Cache::MemoryStore',
                                      'storage_service' => 'local')
  end

  it 'reloads code, shows full errors and logs deprecations' do
    expect(boot(:default)).to include(
      'enable_reloading' => true,
      'eager_load' => false,
      'consider_all_requests_local' => true,
      'deprecation' => 'log',
      'migration_error' => 'page_load',
      'raise_on_missing_callback_actions' => true
    )
  end

  it 'mounts the dev login route' do
    expect(boot(:default)['dev_login']).to eq('controller' => 'dev_sessions', 'action' => 'create')
  end

  it 'logs N+1 warnings in development' do
    expect(boot(:default)).to include('prosopite_rails_logger' => true, 'prosopite_logger' => true)
  end

  # The Rails default (:vips) needs a gem that is not bundled, so a HEIC photo or
  # a shared catch's photo would raise instead of showing.
  it 'makes image variants with mini_magick, as production does' do
    expect(boot(:default)).to include('variant_processor' => 'mini_magick',
                                      'variant_transformer' => 'ActiveStorage::Transformers::ImageMagick')
  end
end
