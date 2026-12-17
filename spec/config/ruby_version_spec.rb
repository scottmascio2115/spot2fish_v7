# frozen_string_literal: true

require 'rails_helper'
require 'open3'

# The Ruby version is pinned in three places (S2F-075): .ruby-version (rbenv,
# ruby/setup-ruby in CI, the cloud session-start hook), the Gemfile `ruby` line
# (Heroku's buildpack and Bundler) and Gemfile.lock RUBY VERSION. If they drift,
# CI tests one Ruby while Heroku deploys another. Ruby 3.3 loses security fixes
# on 2027-03-31; 3.4 is supported until 2028-03-31.
RSpec.describe 'Pinned Ruby version' do
  let(:pinned) { Rails.root.join('.ruby-version').read.strip }

  it 'pins one exact Ruby 3.4 patch in .ruby-version, Gemfile and Gemfile.lock' do
    expect(pinned).to match(/\A3\.4\.\d+\z/)

    gemfile_ruby = Rails.root.join('Gemfile').read[/^ruby ['"]([^'"]+)['"]/, 1]
    expect(gemfile_ruby).to eq(pinned)

    # Bundler appends the patchlevel (`ruby 3.4.13p195`); it names the same release.
    lock_ruby = Rails.root.join('Gemfile.lock').read[/^RUBY VERSION\n\s+ruby (\S+)/, 1]
    expect(lock_ruby&.sub(/p\d+\z/, '')).to eq(pinned)
  end

  it 'runs the suite on the pinned Ruby' do
    expect(RUBY_VERSION).to eq(pinned)
  end

  it 'declares csv and base64 in the Gemfile' do
    # Neither is a default gem from Ruby 3.4 on; our code requires both directly
    # (lib/tasks/us_fishing_spots.rake, app/services/content_moderation_service.rb,
    # spec/support/azurite.rb), so they must not depend on another gem's deps.
    declared = Bundler.definition.dependencies.map(&:name)
    expect(declared).to include('csv', 'base64')
  end

  # QA (S2F-075): declaring them is not the same as loading them. A fresh
  # process under Bundler (no default-gem fallback) must require both and load
  # the rake file that requires csv.
  it 'loads csv, base64 and the csv rake task in a fresh process under Bundler' do
    script = <<~RUBY
      require 'csv'
      require 'base64'
      require 'rake'
      load 'lib/tasks/us_fishing_spots.rake'
      print [CSV.generate_line(%w[a b]).strip, Base64.strict_encode64('hi'),
             Rake::Task.task_defined?('us_fishing_spots:import')].join('|')
    RUBY
    env = { 'BUNDLE_GEMFILE' => Rails.root.join('Gemfile').to_s, 'RUBYOPT' => nil }
    out, status = Open3.capture2e(env, RbConfig.ruby, '-rbundler/setup', '-e', script, chdir: Rails.root.to_s)

    expect(status).to be_success, out
    expect(out).to eq('a,b|aGk=|true')
  end

  it 'CLAUDE.md names the pinned Ruby' do
    expect(Rails.root.join('CLAUDE.md').read).to include("Ruby #{pinned}")
  end
end
