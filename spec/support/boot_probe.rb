# frozen_string_literal: true

require 'cgi'
require 'json'
require 'open3'
require 'rbconfig'
require 'uri'

# Boots the app in a child `bin/rails runner` under another RAILS_ENV and reads
# back what that boot configured. Specs for config/environments/*.rb use it,
# because nothing else in the suite loads those files with their real
# environment: the suite itself only ever boots `test`.
#
#   BootProbe.read(
#     rails_env: 'production',
#     script: '{ "host" => Rails.application.config.action_mailer.default_url_options[:host] }',
#     env: { 'APP_HOST' => 'mail.example.test' },
#     unset: %w[APP_HOST],
#     test_database_url: true
#   ) # => { "host" => "mail.example.test" }
#
# The child inherits this process's environment (PATH, Bundler, gem paths),
# with RAILS_ENV, RACK_ENV and every name in `unset:` removed, then RAILS_ENV
# set to `rails_env:`, then `env:` merged on top. List in `unset:` every
# variable the spec asserts on, so a developer's shell or the CI job cannot
# leak into the result.
#
# `script:` is Ruby source whose last expression is a Hash of JSON-safe values.
# The child prints it as one `PROBE_JSON:<json>` line; other output (production
# logs JSON to STDOUT) may come before or after it, so only the last line with
# that prefix is parsed.
#
# No memoization here: each spec memoizes its own boots, which take seconds.
# Nothing here prints or logs the environment it passes to the child.
module BootProbe
  PREFIX = 'PROBE_JSON:'

  class Failed < StandardError; end

  module_function

  def read(...)
    read_with_output(...).first
  end

  # As read, but returns [result, everything the child printed], so a spec can
  # also check a warning the boot wrote to stderr.
  def read_with_output(rails_env:, script:, env: {}, unset: [], test_database_url: false)
    output, status = Open3.capture2e(
      child_env(rails_env:, env:, unset:, test_database_url:),
      RbConfig.ruby, 'bin/rails', 'runner', wrap(script),
      chdir: Rails.root.to_s
    )
    raise Failed, "#{rails_env} boot failed (#{status}):\n#{output}" unless status.success?

    line = output.lines.reverse.find { |candidate| candidate.start_with?(PREFIX) }
    raise Failed, "#{rails_env} boot printed no #{PREFIX} line:\n#{output}" if line.nil?

    [JSON.parse(line.delete_prefix(PREFIX)), output]
  end

  def child_env(rails_env:, env:, unset:, test_database_url:)
    child = (%w[RAILS_ENV RACK_ENV] + unset.map(&:to_s)).index_with { nil }
    child['RAILS_ENV'] = rails_env.to_s
    child['DATABASE_URL'] = test_database_url_value if test_database_url
    child.merge(env.transform_keys(&:to_s))
  end

  # The suite's own test database, as a URL a production or development boot
  # can use (built the way spec/migrations/rollback_roundtrip_spec.rb does).
  def test_database_url_value
    settings = ActiveRecord::Base.connection_db_config.configuration_hash
    login = [settings[:username], settings[:password]].compact.map { |part| CGI.escape(part.to_s) }.join(':')
    URI::Generic.build(scheme: 'postgres', host: settings[:host] || '', port: settings[:port],
                       userinfo: login.presence, path: "/#{settings[:database]}").to_s
  end

  def wrap(script)
    <<~RUBY
      require 'json'
      boot_probe_result = begin
      #{script}
      end
      $stdout.puts(#{PREFIX.inspect} + JSON.generate(boot_probe_result))
      $stdout.flush
    RUBY
  end
end
