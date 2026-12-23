# frozen_string_literal: true

require 'rails_helper'

# QA companion to spec/config/development_environment_spec.rb. That file pins
# what config/environments/development.rb *configures*; this one reads what a
# development boot actually *runs with* (the live Active Job adapter, the
# Active Storage service object, the mail transport, the deprecators), so an
# initializer that overrode a configured value after the environment file
# loaded would also show up as a named failure. Same BootProbe, same rules: the
# child points DATABASE_URL at the suite's test database, runs no query and
# never touches tmp/caching-dev.txt.
RSpec.describe 'config/environments/development.rb at runtime' do
  script = <<~RUBY
    service = ActiveStorage::Blob.service
    {
      'adapter_name' => ActiveJob::Base.queue_adapter_name.to_s,
      'storage_name' => service.name.to_s,
      'storage_root' => service.respond_to?(:root) ? service.root.to_s.delete_prefix(Rails.root.to_s) : nil,
      'delivery_method' => ActionMailer::Base.delivery_method.to_s,
      'smtp_host' => ActionMailer::Base.smtp_settings[:address].to_s,
      'deprecation_behaviors' => Rails.application.deprecators.each.map { |d| d.behavior.size }.uniq,
      'dev_login_path' => Rails.application.routes.url_helpers.dev_login_path,
      'prosopite_rails_logger' => Prosopite.rails_logger?,
      'caching_marker_exists' => Rails.root.join('tmp/caching-dev.txt').exist?
    }
  RUBY

  boots = {}
  define_method(:boot) do |env = {}|
    boots[env] ||= BootProbe.read(
      rails_env: 'development', script:, env:,
      unset: %w[SOLID_QUEUE_IN_DEV CI], test_database_url: true
    )
  end

  it 'runs jobs on the live async adapter by default and on Solid Queue with SOLID_QUEUE_IN_DEV=1' do
    expect(boot['adapter_name']).to eq('async')
    expect(boot('SOLID_QUEUE_IN_DEV' => '1')['adapter_name']).to eq('solid_queue')
  end

  it 'keeps the live Active Storage service on local disk inside the app' do
    expect(boot).to include('storage_name' => 'local', 'storage_root' => '/storage')
  end

  it 'sends mail only to an SMTP server on this machine' do
    expect(boot).to include('delivery_method' => 'smtp', 'smtp_host' => 'localhost')
  end

  it 'gives every deprecator one behaviour (the log) and exposes the dev login helper and N+1 log flag' do
    expect(boot).to include('deprecation_behaviors' => [1], 'dev_login_path' => '/dev/login',
                            'prosopite_rails_logger' => true)
  end

  it 'boots without creating the dev caching marker' do
    before = Rails.root.join('tmp/caching-dev.txt').exist?
    expect(boot['caching_marker_exists']).to eq(before)
    expect(Rails.root.join('tmp/caching-dev.txt').exist?).to eq(before)
  end
end
