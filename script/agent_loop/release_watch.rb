# frozen_string_literal: true

require 'date'
require 'json'
require 'net/http'
require 'openssl'
require 'time'
require 'uri'

module AgentLoop
  # The post-deploy stage of the feature loop (docs/agent_workflow.md, step 9),
  # used by the release-watcher agent. `main` auto-deploys to Heroku once CI is
  # green, so nothing here deploys: it confirms Heroku released the merge,
  # watches Sentry for the new release, and undoes it if it went bad.
  #
  #   bin/release-watch check                       which credentials exist
  #   bin/release-watch current                     the live release (the rollback target)
  #   bin/release-watch released <sha> [--wait-minutes 60]
  #                                                 wait until Heroku runs <sha>
  #   bin/release-watch watch <sha> --since <iso8601> [--minutes 30]
  #                                                 Sentry: new or regressed errors in <sha>
  #   bin/release-watch slot [--minutes 30] [--cap 6]
  #                                                 may the next card merge now? (rule 8, daily cap)
  #   bin/release-watch rollback <version>          Heroku rollback to a release version
  #   bin/release-watch flag-off <name>             FEATURE_<NAME> off (the kill switch)
  #
  # Every capability needs a credential. With one missing the command says
  # "blind" (exit 3) instead of guessing, and the agent falls back to the next
  # signal (the smoke gate's revision check) or to Scott.
  class ReleaseWatch
    HEROKU_API = 'https://api.heroku.com'
    DEFAULT_APP = 'integration-spot2fish'
    EXIT = { ok: 0, bad: 1, undecided: 2, blind: 3, usage: 64 }.freeze
    SENTRY_FAILURES_TOLERATED = 3 # in a row, before the watch gives up as "unknown"

    CAPABILITIES = {
      heroku: %w[HEROKU_API_KEY],
      sentry: %w[SENTRY_AUTH_TOKEN SENTRY_ORG SENTRY_PROJECT]
    }.freeze

    # A release regressed when, during the watch, Sentry shows for it:
    THRESHOLDS = {
      new_issue_events: 5, # an issue first seen in this release with this many events...
      new_issue_users: 2,  # ...or this many affected users,
      new_issues: 3        # or this many distinct new issues, however quiet,
      # or any issue we had resolved that came back (Sentry: substatus regressed).
    }.freeze

    SHA = /\A[0-9a-f]{7,40}\z/

    class Blind < StandardError; end
    class Error < StandardError; end

    # Minimal JSON-over-HTTPS client that honours https_proxy (agent sandboxes
    # egress through one); specs inject a fake with the same #call.
    class Http
      NETWORK_ERRORS = [SocketError, SystemCallError, IOError, Timeout::Error, OpenSSL::SSL::SSLError].freeze
      VERBS = { get: Net::HTTP::Get, post: Net::HTTP::Post, patch: Net::HTTP::Patch }.freeze

      def call(method, url, headers: {}, body: nil)
        uri = URI(url)
        req = VERBS.fetch(method).new(uri)
        headers.each { |k, v| req[k] = v }
        req.body = body if body
        proxy = uri.find_proxy
        res = Net::HTTP.start(uri.host, uri.port, proxy&.host, proxy&.port, proxy&.user, proxy&.password,
                              use_ssl: true, open_timeout: 10, read_timeout: 30) { |h| h.request(req) }
        [res.code.to_i, res.body.to_s]
      rescue *NETWORK_ERRORS => e
        [0, "cannot reach #{uri.host} (#{e.class}); is it allowed by the session's network policy?"]
      end
    end

    # A commit is "records only" when every file it changed is a loop record
    # (docs/agent_workflow.md rule 12). Unknown commits count as code.
    class GitRecords
      RECORDS = [%r{\Awork/cards/(?!_template\.md\z)[^/]+\.md\z}, %r{\Awork/decisions\.md\z}, %r{\Awork/ideas\.md\z},
                 %r{\Awork/(releases|triage|release_notes|evals|announcements)/}].freeze

      def initialize(repo: Dir.pwd)
        @repo = repo
      end

      def call(commit)
        return false if commit.to_s.empty?

        out = IO.popen(['git', '-C', @repo, 'diff-tree', '--no-commit-id', '--name-only', '-r', '-m', '--first-parent',
                        commit], err: File::NULL, &:read)
        files = out.to_s.split("\n").reject(&:empty?)
        Process.last_status.success? && files.any? && files.all? { |f| RECORDS.any? { |r| r.match?(f) } }
      end
    end

    attr_reader :env

    def initialize(env: ENV, http: Http.new, sleeper: ->(s) { sleep(s) }, clock: -> { Time.now.utc })
      @slug_commits = {}
      @env = env
      @http = http
      @sleep = sleeper
      @clock = clock
    end

    def app = env.fetch('HEROKU_APP', DEFAULT_APP)

    def check
      caps = CAPABILITIES.to_h do |cap, keys|
        missing = keys.select { |k| env[k].to_s.strip.empty? }
        [cap.to_s, { 'ready' => missing.empty?, 'missing' => missing }]
      end
      { 'app' => app, 'capabilities' => caps, 'missing' => caps.values.flat_map { |c| c['missing'] } }
    end

    def ready?(cap) = check['capabilities'].fetch(cap.to_s)['ready']

    # ---- Heroku -------------------------------------------------------------

    # The release Heroku is serving now, with the commit it was built from.
    def current
      require!(:heroku)
      live = releases.find { |r| r['current'] } || releases.first
      raise Error, 'Heroku returned no releases' unless live

      describe(live)
    end

    # Whether the release slot is free (docs/agent_workflow.md rule 8 and the
    # "Max releases per day" setting). Every Heroku release starts a watch, not
    # just code: a flag moved by flag-rollout (a config-var release) or a
    # rollback is watched too, so the newest release of any kind must be at
    # least `minutes` old and finished. Code releases are counted per day in
    # US Eastern time; a deploy whose commit only touched loop records (rule
    # 12) does not count, which `records_only` decides from the commit.
    def slot(minutes: 30, cap: 6, records_only: GitRecords.new)
      require!(:heroku)
      list = releases(max: 50)
      raise Error, 'Heroku returned no releases' if list.empty?

      now = @clock.call
      newest = describe(list.first)
      age = ((now - Time.iso8601(newest['created_at'])) / 60).floor
      today = list.select { |r| r['status'] == 'succeeded' && Time.iso8601(r['created_at']) >= eastern_midnight(now) }
      code = today.select { |r| r['description'].to_s.start_with?('Deploy ') }.map { |r| describe(r) }
      counted = code.reject { |r| records_only.call(r['commit']) }
      details = { 'newest' => newest, 'minutes_since_newest' => age,
                  'code_releases_today_et' => counted.map { |r| r.slice('version', 'commit') },
                  'cap' => cap }
      reason = if newest['status'] == 'pending'
                 "release v#{newest['version']} is still being made"
               elsif age < minutes
                 "release v#{newest['version']} (#{newest['description']}) went out #{age} min ago; " \
                   "its #{minutes}-minute watch is not over"
               elsif counted.size >= cap
                 "#{counted.size} of #{cap} code releases already made today (US Eastern)"
               end
      return verdict('busy', details.merge('reason' => reason)) if reason

      verdict('free', details)
    end

    # Waits until Heroku's current release runs `sha` (auto-deploy waits for CI
    # on main first, then builds, then runs the release phase). A release of
    # that commit that failed (release phase: migrations, storage guard) ends
    # the wait at once.
    def released(sha, wait_minutes: 60, poll_seconds: 30)
      require!(:heroku)
      sha = valid_sha!(sha)
      deadline = @clock.call + (wait_minutes * 60)
      loop do
        list = releases.map { |r| describe(r) }
        mine = list.find { |r| same_commit?(r['commit'], sha) }
        if mine && mine['status'] == 'succeeded' && mine['current']
          return verdict('released', mine.merge('previous' => previous_of(list, mine)))
        end
        if mine && mine['status'] == 'failed'
          return verdict('failed',
                         mine.merge('previous' => previous_of(list, mine)))
        end
        if @clock.call >= deadline
          return verdict('timeout', 'live' => list.find { |r| r['current'] },
                                    'reason' => "no successful release of #{sha[0, 12]} after #{wait_minutes} minutes")
        end

        @sleep.call(poll_seconds)
      end
    end

    def rollback(version)
      require!(:heroku)
      raise ArgumentError, 'rollback needs a release version number' unless version.to_s.match?(/\A\d+\z/)

      body = heroku(:post, "/apps/#{app}/releases", body: { release: version.to_s })
      verdict('rolled_back', 'to' => Integer(version), 'release' => body['version'])
    end

    # FEATURE_<NAME> removed = off for everyone (lib/feature_flag.rb). Changing
    # a config var restarts the dynos; no build.
    def flag_off(name)
      require!(:heroku)
      key = "FEATURE_#{name.to_s.upcase.gsub(/[^A-Z0-9]+/, '_')}"
      raise ArgumentError, 'flag-off needs a flag name' if key == 'FEATURE_'

      heroku(:patch, "/apps/#{app}/config-vars", body: { key => nil })
      verdict('flag_off', 'flag' => key)
    end

    # ---- Sentry -------------------------------------------------------------

    # Polls Sentry for `minutes` and returns as soon as the release regresses.
    # The app tags every event with its commit (lib/sentry_context.rb), so
    # "this release" is exact; `since` (when it went live) is the fallback for
    # events Sentry got without a release.
    def watch(sha, since:, minutes: 30, interval_seconds: 120)
      require!(:sentry)
      sha = valid_sha!(sha)
      since = Time.iso8601(since.to_s).utc
      deadline = @clock.call + (minutes * 60)
      checks = 0
      failures = []
      loop do
        checks += 1
        begin
          reasons = sentry_regressions(sha, since)
          failures.clear
          return verdict('regressed', 'checks' => checks, 'reasons' => reasons) if reasons.any?
        rescue Error => e
          failures << e.message
          if failures.size >= SENTRY_FAILURES_TOLERATED
            return verdict('unknown', 'checks' => checks, 'reasons' => failures.uniq)
          end
        end
        return verdict('healthy', 'checks' => checks, 'minutes' => minutes) if @clock.call >= deadline

        @sleep.call(interval_seconds)
      end
    end

    def sentry_regressions(sha, since)
      age_minutes = (((@clock.call - since) / 60).ceil + 5).clamp(5, 24 * 60)
      issues = (sentry_issues("is:unresolved release:#{sha}") +
                sentry_issues("is:unresolved age:-#{age_minutes}m")).uniq { |i| i['id'] }
      new_issues = issues.select { |i| i['firstSeen'] && Time.iso8601(i['firstSeen']) >= since }
      reasons = new_issues.filter_map do |i|
        loud = i['count'].to_i >= THRESHOLDS[:new_issue_events] || i['userCount'].to_i >= THRESHOLDS[:new_issue_users]
        "new issue #{label(i)} (#{i['count']} events, #{i['userCount']} users)" if loud
      end
      issues.each do |i|
        reasons << "regressed issue #{label(i)} is back in this release" if i['substatus'] == 'regressed'
      end
      if new_issues.size >= THRESHOLDS[:new_issues]
        reasons << "#{new_issues.size} new issues since the release went live"
      end
      reasons.uniq
    end

    # ---- CLI ----------------------------------------------------------------

    USAGE = <<~TEXT
      usage: bin/release-watch check
             bin/release-watch current
             bin/release-watch released <sha> [--wait-minutes 60]
             bin/release-watch watch <sha> --since <iso8601> [--minutes 30]
             bin/release-watch slot [--minutes 30] [--cap 6]
             bin/release-watch rollback <version>
             bin/release-watch flag-off <name>
      env:   HEROKU_API_KEY [HEROKU_APP]; SENTRY_AUTH_TOKEN SENTRY_ORG SENTRY_PROJECT [SENTRY_URL]
      exit:  0 ok/released/healthy/free, 1 failed/regressed/error, 2 timeout, Sentry unreadable or slot busy,
             3 blind, 64 usage
    TEXT

    VERDICT_EXIT = { 'failed' => :bad, 'regressed' => :bad, 'timeout' => :undecided, 'unknown' => :undecided,
                     'busy' => :undecided }.freeze

    def self.cli(argv, out: $stdout, watcher: new)
      command = argv.shift
      args, opts = parse(argv)
      result = run(watcher, command, args, opts)
      out.puts JSON.pretty_generate(result)
      return result['missing'].empty? ? EXIT[:ok] : EXIT[:blind] if command == 'check'

      EXIT.fetch(VERDICT_EXIT.fetch(result['verdict'], :ok))
    rescue Blind => e
      out.puts JSON.pretty_generate('verdict' => 'blind', 'missing' => e.message.split(', '))
      EXIT[:blind]
    rescue ArgumentError, IndexError => e
      warn "bin/release-watch: #{e.message}"
      warn USAGE
      EXIT[:usage]
    rescue Error => e
      out.puts JSON.pretty_generate('verdict' => 'error', 'error' => e.message)
      EXIT[:bad]
    end

    def self.run(watcher, command, args, opts)
      case command
      when 'check' then watcher.check
      when 'current' then watcher.current
      when 'released' then watcher.released(args.fetch(0), wait_minutes: opts.fetch('--wait-minutes', 60))
      when 'watch'
        watcher.watch(args.fetch(0), since: opts.fetch('--since'), minutes: opts.fetch('--minutes', 30))
      when 'slot' then watcher.slot(minutes: opts.fetch('--minutes', 30), cap: opts.fetch('--cap', 6))
      when 'rollback' then watcher.rollback(args.fetch(0))
      when 'flag-off' then watcher.flag_off(args.fetch(0))
      else raise ArgumentError, "unknown command #{command.inspect}"
      end
    end

    def self.parse(argv)
      args = []
      opts = {}
      until argv.empty?
        arg = argv.shift
        case arg
        when '--wait-minutes', '--minutes', '--cap' then opts[arg] = Integer(argv.shift)
        when '--since' then opts[arg] = argv.shift.to_s
        when /\A--/ then raise ArgumentError, "unknown option #{arg}"
        else args << arg
        end
      end
      [args, opts]
    end

    private

    def verdict(state, details) = { 'verdict' => state }.merge(details).merge('at' => @clock.call.iso8601)

    def require!(cap)
      missing = check['capabilities'].fetch(cap.to_s)['missing']
      raise Blind, missing.join(', ') if missing.any?
    end

    def valid_sha!(sha)
      sha = sha.to_s.downcase
      raise ArgumentError, "not a commit sha: #{sha.inspect}" unless sha.match?(SHA)

      sha
    end

    def same_commit?(commit, sha) = !commit.to_s.empty? && (commit.start_with?(sha) || sha.start_with?(commit))

    def previous_of(list, release)
      prior = list.find { |r| r['version'] < release['version'] && r['status'] == 'succeeded' }
      prior&.slice('version', 'commit')
    end

    def label(issue) = "#{issue['shortId'] || issue['id']}: #{issue['title']}"

    # Newest first. A release made by a config change has the same slug as the
    # one before it, so the commit always comes from the slug.
    def releases(max: 20)
      heroku(:get, "/apps/#{app}/releases", headers: { 'Range' => "version ..; order=desc, max=#{max}" })
    end

    # Midnight US Eastern (the daily release cap's day) before `utc`, in UTC.
    # DST: second Sunday of March 2 AM to first Sunday of November 2 AM.
    def eastern_midnight(utc)
      offset = eastern_offset_hours(utc)
      local = utc + (offset * 3600)
      Time.utc(local.year, local.month, local.day) - (offset * 3600)
    end

    def eastern_offset_hours(utc)
      dst_start = Time.utc(utc.year, 3, nth_sunday(utc.year, 3, 2).day, 7)
      dst_end = Time.utc(utc.year, 11, nth_sunday(utc.year, 11, 1).day, 6)
      utc >= dst_start && utc < dst_end ? -4 : -5
    end

    def nth_sunday(year, month, nth)
      first = Date.new(year, month, 1)
      first + ((7 - first.wday) % 7) + (7 * (nth - 1))
    end

    def describe(release)
      slug = release.dig('slug', 'id')
      commit = slug && (@slug_commits[slug] ||= heroku(:get, "/apps/#{app}/slugs/#{slug}")['commit'])
      { 'version' => release['version'], 'status' => release['status'], 'current' => release['current'] == true,
        'commit' => commit, 'created_at' => release['created_at'], 'description' => release['description'] }
    end

    def heroku(method, path, headers: {}, body: nil)
      status, text = @http.call(method, "#{HEROKU_API}#{path}", body: body && JSON.generate(body), headers: {
        'Accept' => 'application/vnd.heroku+json; version=3',
        # Net::HTTP stops decompressing responses once a Range header is set
        # (the releases list needs one), and Heroku gzips that list.
        'Accept-Encoding' => 'identity',
        'Authorization' => "Bearer #{env['HEROKU_API_KEY']}",
        'Content-Type' => 'application/json'
      }.merge(headers))
      raise Error, "Heroku #{method.upcase} #{path} returned #{status}: #{text[0, 200]}" unless status.between?(200,
                                                                                                                299)

      JSON.parse(text)
    end

    def sentry_issues(query)
      base = env.fetch('SENTRY_URL', 'https://sentry.io').chomp('/')
      params = URI.encode_www_form(query: query, statsPeriod: '24h', limit: 100)
      url = "#{base}/api/0/projects/#{env['SENTRY_ORG']}/#{env['SENTRY_PROJECT']}/issues/?#{params}"
      status, text = @http.call(:get, url, headers: { 'Authorization' => "Bearer #{env['SENTRY_AUTH_TOKEN']}" })
      raise Error, "Sentry issues returned #{status}: cannot see errors (#{text[0, 120]})" unless status == 200

      JSON.parse(text)
    end
  end
end
