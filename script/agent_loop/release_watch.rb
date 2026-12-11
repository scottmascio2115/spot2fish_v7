# frozen_string_literal: true

require 'json'
require 'net/http'
require 'time'
require 'uri'

module AgentLoop
  # Deploys a merged commit to Heroku, watches it, and undoes it if it goes
  # bad. Used by the release-watcher agent. Every capability depends on a
  # credential; with one missing the matching step reports "blind" instead of
  # guessing, and the loop falls back to asking Scott.
  #
  #   bin/release-watch check                    # which credentials exist
  #   bin/release-watch deploy <sha>             # Heroku build from GitHub tarball
  #   bin/release-watch flag <name> on|admins|off
  #   bin/release-watch watch --since <iso8601> [--minutes 30]
  #   bin/release-watch rollback <release-version>
  class ReleaseWatch
    HEROKU_API = 'https://api.heroku.com'
    SENTRY_API = 'https://sentry.io/api/0'
    DEFAULT_APP = 'integration-spot2fish'
    DEFAULT_REPO = 'scottmascio2115/spot2fish_v7'

    CAPABILITIES = {
      deploy: %w[HEROKU_API_KEY],
      rollback: %w[HEROKU_API_KEY],
      flags: %w[HEROKU_API_KEY],
      errors: %w[SENTRY_AUTH_TOKEN SENTRY_ORG SENTRY_PROJECT],
      health: %w[SMOKE_BASE_URL]
    }.freeze

    # Regression thresholds during the watch window.
    THRESHOLDS = {
      health_failures_in_a_row: 3, # GET <SMOKE_BASE_URL>/up must return 200
      new_issue_events: 5,         # a Sentry issue first seen after deploy with this many events...
      new_issue_users: 3,          # ...or this many users
      new_issues: 3                # or this many distinct new issues
    }.freeze

    # Minimal HTTP client so specs can inject a fake.
    class Http
      def call(method, url, headers: {}, body: nil)
        uri = URI(url)
        req = Net::HTTP.const_get(method.to_s.capitalize).new(uri)
        headers.each { |k, v| req[k] = v }
        req.body = body if body
        res = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == 'https', open_timeout: 10,
                                                  read_timeout: 30) do |h|
          h.request(req)
        end
        [res.code.to_i, res.body.to_s]
      rescue StandardError => e
        [0, e.message]
      end
    end

    attr_reader :env

    def initialize(env: ENV, http: Http.new, sleeper: ->(s) { sleep(s) }, clock: -> { Time.now.utc })
      @env = env
      @http = http
      @sleep = sleeper
      @clock = clock
    end

    def app = env.fetch('HEROKU_APP', DEFAULT_APP)

    def capabilities
      CAPABILITIES.to_h do |cap, keys|
        missing = keys.select { |k| env[k].to_s.strip == '' }
        [cap, { ready: missing.empty?, missing: missing }]
      end
    end

    # Autonomous release needs all of them; anything less and the releaser
    # merges, then hands the deploy to Scott.
    def autonomous? = capabilities.values.all? { |c| c[:ready] }

    def check
      caps = capabilities
      { autonomous: autonomous?, app: app, capabilities: caps,
        missing: caps.values.flat_map { |c| c[:missing] }.uniq }
    end

    # ---- Heroku -------------------------------------------------------------

    def current_release
      status, body = heroku(:get, "/apps/#{app}/releases", headers: { 'Range' => 'version ..; order=desc, max=1' })
      raise "Heroku releases: HTTP #{status} #{body[0, 200]}" unless status.between?(200, 299)

      JSON.parse(body).first
    end

    def deploy(sha, poll_seconds: 15, timeout_seconds: 1200)
      require_cap!(:deploy)
      previous = current_release
      repo = env.fetch('GITHUB_REPOSITORY', DEFAULT_REPO)
      payload = { source_blob: { url: "https://github.com/#{repo}/archive/#{sha}.tar.gz", version: sha } }
      status, body = heroku(:post, "/apps/#{app}/builds", body: payload.to_json)
      raise "Heroku build: HTTP #{status} #{body[0, 200]}" unless status.between?(200, 299)

      build = JSON.parse(body)
      waited = 0
      while build['status'] == 'pending'
        raise "build #{build['id']} still pending after #{timeout_seconds}s" if waited >= timeout_seconds

        @sleep.call(poll_seconds)
        waited += poll_seconds
        _, b = heroku(:get, "/apps/#{app}/builds/#{build['id']}")
        build = JSON.parse(b)
      end
      { sha: sha, build: build['id'], status: build['status'], previous_release: previous&.fetch('version', nil),
        started_at: @clock.call.iso8601 }
    end

    def rollback(version)
      require_cap!(:rollback)
      status, body = heroku(:post, "/apps/#{app}/releases", body: { release: version.to_s }.to_json)
      raise "Heroku rollback: HTTP #{status} #{body[0, 200]}" unless status.between?(200, 299)

      { rolled_back_to: version, release: JSON.parse(body)['version'] }
    end

    # FEATURE_<NAME>: unset/off = dark, admins = admins only, on = everyone.
    # Setting a config var restarts the dynos, no build needed.
    def flag(name, value)
      require_cap!(:flags)
      key = FlagName.key(name)
      val = value.to_s == 'off' ? nil : value.to_s
      raise ArgumentError, 'flag value must be on, admins or off' unless [nil, 'on', 'admins'].include?(val)

      status, body = heroku(:patch, "/apps/#{app}/config-vars", body: { key => val }.to_json)
      raise "Heroku config-vars: HTTP #{status} #{body[0, 200]}" unless status.between?(200, 299)

      { flag: key, value: val || 'off' }
    end

    # ---- Watch --------------------------------------------------------------

    def watch(since:, minutes: 30, interval_seconds: 60)
      deadline = @clock.call + (minutes * 60)
      failures_in_a_row = 0
      checks = 0
      blind = %i[errors health].reject { |c| capabilities[c][:ready] }
      loop do
        checks += 1
        if capabilities[:health][:ready]
          failures_in_a_row = healthy? ? 0 : failures_in_a_row + 1
          if failures_in_a_row >= THRESHOLDS[:health_failures_in_a_row]
            return verdict(:regressed, checks, blind, ["health check failed #{failures_in_a_row} times in a row"])
          end
        end
        if capabilities[:errors][:ready]
          reasons = sentry_regressions(since)
          return verdict(:regressed, checks, blind, reasons) if reasons.any?
        end
        break if @clock.call >= deadline

        @sleep.call(interval_seconds)
      end
      verdict(blind.size == 2 ? :blind : :healthy, checks, blind, [])
    end

    def healthy?
      status, = @http.call(:get, "#{env.fetch('SMOKE_BASE_URL').chomp('/')}/up")
      status == 200
    end

    def sentry_regressions(since)
      query = URI.encode_www_form(query: "is:unresolved firstSeen:>#{Time.parse(since).utc.iso8601}",
                                  statsPeriod: '24h')
      url = "#{SENTRY_API}/projects/#{env['SENTRY_ORG']}/#{env['SENTRY_PROJECT']}/issues/?#{query}"
      status, body = @http.call(:get, url, headers: { 'Authorization' => "Bearer #{env['SENTRY_AUTH_TOKEN']}" })
      return ["Sentry API HTTP #{status}: cannot see errors"] unless status == 200

      issues = JSON.parse(body)
      loud = issues.select do |i|
        i['count'].to_i >= THRESHOLDS[:new_issue_events] || i['userCount'].to_i >= THRESHOLDS[:new_issue_users]
      end
      reasons = loud.map do |i|
        "new Sentry issue #{i['shortId'] || i['id']}: #{i['title']} (#{i['count']} events, #{i['userCount']} users)"
      end
      if issues.size >= THRESHOLDS[:new_issues] && reasons.empty?
        reasons << "#{issues.size} new Sentry issues since deploy"
      end
      reasons
    end

    module FlagName
      def self.key(name) = "FEATURE_#{name.to_s.upcase.gsub(/[^A-Z0-9]+/, '_')}"
    end

    # ---- CLI ----------------------------------------------------------------

    def self.cli(argv, out: $stdout, watcher: new)
      cmd = argv.shift
      result =
        case cmd
        when 'check' then watcher.check
        when 'deploy' then watcher.deploy(argv.fetch(0))
        when 'rollback' then watcher.rollback(argv.fetch(0))
        when 'flag' then watcher.flag(argv.fetch(0), argv.fetch(1))
        when 'watch'
          opts = argv.each_slice(2).to_h
          watcher.watch(since: opts.fetch('--since'), minutes: opts.fetch('--minutes', '30').to_i)
        else
          out.puts 'usage: bin/release-watch check | deploy <sha> | flag <name> on|admins|off | ' \
                   'watch --since <iso8601> [--minutes N] | rollback <version>'
          return 64
        end
      out.puts JSON.pretty_generate(result)
      exit_code_for(cmd, result)
    rescue MissingCredentials => e
      out.puts JSON.pretty_generate(blind: true, error: e.message)
      3
    end

    def self.exit_code_for(cmd, result)
      case cmd
      when 'check' then result[:autonomous] ? 0 : 3
      when 'watch' then { healthy: 0, regressed: 1, blind: 3 }.fetch(result[:verdict])
      when 'deploy' then result[:status] == 'succeeded' ? 0 : 1
      else 0
      end
    end

    class MissingCredentials < StandardError; end

    private

    def verdict(state, checks, blind, reasons)
      { verdict: state, checks: checks, blind_to: blind, reasons: reasons, at: @clock.call.iso8601 }
    end

    def require_cap!(cap)
      missing = capabilities.fetch(cap)[:missing]
      raise MissingCredentials, "#{cap} needs #{missing.join(', ')}" if missing.any?
    end

    def heroku(method, path, headers: {}, body: nil)
      @http.call(method, "#{HEROKU_API}#{path}", body: body, headers: {
        'Accept' => 'application/vnd.heroku+json; version=3',
        'Authorization' => "Bearer #{env['HEROKU_API_KEY']}",
        'Content-Type' => 'application/json'
      }.merge(headers))
    end
  end
end
