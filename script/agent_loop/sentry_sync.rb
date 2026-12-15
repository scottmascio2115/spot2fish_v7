# frozen_string_literal: true

require 'json'
require 'net/http'
require 'open3'
require 'openssl'
require 'time'
require 'uri'
require_relative 'untrusted_text'

module AgentLoop
  # The weekly Sentry hand-off for the feature loop (docs/agent_workflow.md,
  # step 1e). Three moves, all deterministic, so no agent ever writes to Sentry:
  #
  #   intake   which unresolved issues nobody is working on yet (read-only)
  #   record   after triage: note on each issue which idea now owns it, or that
  #            it was skipped as noise
  #   resolve  mark an issue resolved once the PR that fixes it is merged, the
  #            post-deploy gate passed for a release containing it, it soaked,
  #            and Sentry saw no event since that release went live
  #
  # State lives where it survives an ephemeral session: notes on the Sentry
  # issue ("spot2fish-agent: claimed I-012") and `Sentry-Issue: <id>` lines in
  # pull request bodies. work/ideas.md and the cards are read as a fallback.
  class SentrySync
    NOTE_PREFIX = 'spot2fish-agent:'
    NOTE = /\A#{Regexp.escape(NOTE_PREFIX)} (claimed|skipped|resolved|reopened)\b/
    PR_TRAILER = /^\s*Sentry-Issue:\s*([\d,\s]+)$/i
    GATE_TITLE = /\APost-deploy gate ([0-9a-f]{7,40})\z/
    EXIT_CODES = { ok: 0, config: 1, api: 2 }.freeze
    WAIT_OPEN_PR = 'another PR for it is still open'
    WAIT_GATE = 'no successful post-deploy gate for a release containing it'
    HANDED_BACK = %w[reopened claimed].freeze
    UNTRUSTED_FIELDS = %i[title culprit].freeze

    class Error < StandardError; end

    Issue = Struct.new(:id, :short_id, :title, :culprit, :level, :events, :users, :first_seen, :last_seen,
                       :status, :permalink, keyword_init: true) do
      def self.from_api(attrs)
        new(id: attrs['id'].to_s, short_id: attrs['shortId'], title: attrs['title'], culprit: attrs['culprit'],
            level: attrs['level'], events: attrs['count'].to_i, users: attrs['userCount'].to_i,
            first_seen: SentrySync.time(attrs['firstSeen']), last_seen: SentrySync.time(attrs['lastSeen']),
            status: attrs['status'], permalink: attrs['permalink'])
      end

      def to_h = super.transform_values { |v| v.is_a?(Time) ? v.utc.iso8601 : v }
    end

    Note = Struct.new(:kind, :text, :at, keyword_init: true)

    PullRef = Struct.new(:number, :url, :state, :merge_sha, :merged_at, keyword_init: true) do
      def merged? = !merged_at.nil?
    end

    def self.time(value) = value && Time.iso8601(value.to_s)

    def initialize(sentry:, github:, ideas_text: '', cards: {}, now: Time.now.utc)
      @sentry = sentry
      @github = github
      @repo_refs = self.class.repo_refs(ideas_text, cards)
      @now = now
      @notes = {}
    end

    # --- intake ---------------------------------------------------------

    # Unresolved issues seen in the last `days` days, most frequent first, that
    # need triage: never seen by the loop, regressed after we resolved them,
    # still firing after a fix went live, or claimed so long ago that the claim
    # went stale (the idea was dropped or the card blocked). At most `limit`.
    def intake(limit:, days:, stale_days:)
      refs = pull_refs
      picked = []
      in_flight = 0
      @sentry.unresolved(days: days).each do |issue|
        break if picked.size >= limit

        reason = intake_reason(issue, refs, stale_days)
        reason ? picked << untrusted_entry(issue).merge(reason: reason) : in_flight += 1
      end
      { 'untrusted_fields' => UNTRUSTED_FIELDS.map(&:to_s), 'issues' => picked.map { |h| h.transform_keys(&:to_s) },
        'in_flight_or_skipped' => in_flight }
    end

    # Whoever triggers an error writes its title and culprit (an exception
    # message can carry a request param). The batch the triager reads gets them
    # as one sanitized line each, and `suspect` names any instruction-like text
    # so the idea built on it waits for Scott (docs/untrusted_input.md).
    def untrusted_entry(issue)
      raw = issue.to_h
      suspect = UNTRUSTED_FIELDS.flat_map { |f| UntrustedText.suspects(raw[f]) }.uniq
      entry = raw.merge(UNTRUSTED_FIELDS.to_h { |f| [f, UntrustedText.sanitize(raw[f])] })
      suspect.any? ? entry.merge(suspect: suspect) : entry
    end

    # --- record ---------------------------------------------------------

    # After triage: each issue in the intake batch either belongs to an idea in
    # work/ideas.md (a `- Sentry:` line names it) and is claimed for it, or the
    # triager judged it noise/P3 and it is marked skipped.
    def record(batch, skip_reason:, dry_run:)
      batch.fetch('issues').map do |entry|
        id = entry.fetch('id').to_s
        idea = idea_for(id)
        text = idea ? "#{NOTE_PREFIX} claimed #{idea}" : "#{NOTE_PREFIX} skipped #{skip_reason}"
        @sentry.add_note(id, text) unless dry_run
        { 'id' => id, 'action' => idea ? 'claimed' : 'skipped', 'idea' => idea, 'note' => text }
      end
    end

    # --- resolve --------------------------------------------------------

    def resolve(soak_hours:, dry_run:, merged_within_days: 30)
      refs = pull_refs
      cutoff = @now - (merged_within_days * 86_400)
      refs.filter_map do |id, prs|
        merged = prs.select(&:merged?).select { |pr| pr.merged_at >= cutoff }
        next if merged.empty?

        resolve_one(id, prs, merged.max_by(&:merged_at), soak_hours, dry_run).merge('id' => id)
      rescue Error => e
        { 'id' => id, 'action' => 'error', 'why' => e.message }
      end
    end

    # --- shared ---------------------------------------------------------

    # { issue_id => { idea: 'I-012' } or { card: 'S2F-014' } } from the repo.
    def self.repo_refs(ideas_text, cards)
      refs = {}
      ideas_text.split(/^(?=## I-\d+)/).each do |block|
        idea = block[/\A## (I-\d+)/, 1] or next
        next if block.match?(/^- Status:\s*dropped/i)

        sentry_line = block[/^- Sentry:(.*)$/, 1] or next
        sentry_line.scan(/\b\d+\b/).each { |id| refs[id] ||= { idea: idea } }
      end
      cards.each do |card_id, text|
        line = text[/^sentry_issues:(.*)$/, 1] or next
        line.scan(/\b\d+\b/).each { |id| refs[id] = { card: card_id } }
      end
      refs
    end

    def self.cli(argv, out: $stdout, env: ENV, root: Dir.pwd)
      command = argv.shift
      opts = parse(argv)
      sync = new(sentry: SentryApi.from_env(env), github: GitHubApi.from_env(env, root: root),
                 ideas_text: read(File.join(root, 'work/ideas.md')), cards: read_cards(root))
      out.puts JSON.pretty_generate(sync.run(command, opts))
      EXIT_CODES[:ok]
    rescue ArgumentError, KeyError => e
      warn "bin/sentry-sync: #{e.message}"
      warn USAGE
      EXIT_CODES[:config]
    rescue Error => e
      warn "bin/sentry-sync: #{e.message}"
      EXIT_CODES[:api]
    end

    USAGE = <<~TEXT
      usage: bin/sentry-sync intake  [--limit 5] [--days 14] [--stale-days 14]
             bin/sentry-sync record  --batch FILE [--skip-reason TEXT] [--dry-run]
             bin/sentry-sync resolve [--soak-hours 12] [--dry-run]
      env:   SENTRY_AUTH_TOKEN, SENTRY_ORG, SENTRY_PROJECT [, SENTRY_URL]; gh authenticated
    TEXT

    def run(command, opts)
      case command
      when 'intake' then intake(limit: opts[:limit], days: opts[:days], stale_days: opts[:stale_days])
      when 'record'
        batch = JSON.parse(File.read(opts.fetch(:batch) { raise ArgumentError, 'record needs --batch FILE' }))
        { 'recorded' => record(batch, skip_reason: opts[:skip_reason], dry_run: opts[:dry_run]) }
      when 'resolve' then { 'issues' => resolve(soak_hours: opts[:soak_hours], dry_run: opts[:dry_run]) }
      else raise ArgumentError, "unknown command #{command.inspect}"
      end
    end

    def self.parse(argv)
      opts = { limit: 5, days: 14, stale_days: 14, soak_hours: 12, dry_run: false,
               skip_reason: 'triaged as noise or P3; see work/triage/' }
      until argv.empty?
        case (arg = argv.shift)
        when '--limit' then opts[:limit] = Integer(argv.shift)
        when '--days' then opts[:days] = Integer(argv.shift)
        when '--stale-days' then opts[:stale_days] = Integer(argv.shift)
        when '--soak-hours' then opts[:soak_hours] = Integer(argv.shift)
        when '--batch' then opts[:batch] = argv.shift
        when '--skip-reason' then opts[:skip_reason] = argv.shift
        when '--dry-run' then opts[:dry_run] = true
        else raise ArgumentError, "unknown option #{arg}"
        end
      end
      opts
    end

    def self.read(path) = File.exist?(path) ? File.read(path, encoding: 'UTF-8') : ''

    def self.read_cards(root)
      Dir[File.join(root, 'work/cards/*.md')].reject { |p| File.basename(p) == '_template.md' }
                                             .to_h { |p| [File.basename(p, '.md')[/\AS2F-\d+/] || p, read(p)] }
    end

    private

    def intake_reason(issue, refs, stale_days)
      note = latest_note(issue.id)
      return 'reopened' if note&.kind == 'reopened'
      return 'regressed' if note&.kind == 'resolved'

      prs = refs.fetch(issue.id, [])
      return nil if prs.any? || note&.kind == 'skipped' || @repo_refs.key?(issue.id)
      return nil if note&.kind == 'claimed' && note.at > @now - (stale_days * 86_400)

      note&.kind == 'claimed' ? 'stale_claim' : 'new'
    end

    def resolve_one(id, prs, fix, soak_hours, dry_run)
      base = { 'pr' => fix.number, 'merge_sha' => fix.merge_sha }
      return base.merge('action' => 'wait', 'why' => WAIT_OPEN_PR) if prs.any? { |ref| ref.state == 'open' }

      gate = @github.gate_covering(fix.merge_sha, after: fix.merged_at)
      return base.merge('action' => 'wait', 'why' => WAIT_GATE) unless gate

      live_since = gate[:completed_at]
      base = base.merge('gate' => gate[:url], 'live_since' => live_since.iso8601)
      soaked_at = live_since + (soak_hours * 3600)
      return base.merge('action' => 'wait', 'why' => "soaking until #{soaked_at.iso8601}") if @now < soaked_at

      issue = @sentry.issue(id)
      return base.merge('action' => 'none', 'why' => 'already resolved in Sentry') if issue.status == 'resolved'
      return still_firing(issue, live_since, base, dry_run) if issue.last_seen && issue.last_seen > live_since

      unless dry_run
        @sentry.resolve(id)
        @sentry.add_note(id, "#{NOTE_PREFIX} resolved by PR ##{fix.number} (#{fix.merge_sha.to_s[0, 12]}), " \
                             "live since #{live_since.iso8601} per #{gate[:url]}, no events since")
      end
      base.merge('action' => 'resolved')
    end

    # Seen again after the fix went live: never resolve. Say so once on the
    # issue; intake then hands it back to triage as `reopened`.
    def still_firing(issue, live_since, base, dry_run)
      result = base.merge('action' => 'still_firing', 'last_seen' => issue.last_seen.iso8601)
      reported = notes(issue.id).any? { |n| HANDED_BACK.include?(n.kind) && n.at > live_since }
      return result.merge('why' => 'already handed back to triage') if reported

      unless dry_run
        @sentry.add_note(issue.id, "#{NOTE_PREFIX} reopened: still seen at #{issue.last_seen.iso8601}, " \
                                   "after PR ##{base['pr']} went live at #{live_since.iso8601}")
      end
      result
    end

    def latest_note(id) = notes(id).max_by(&:at)

    def notes(id)
      @notes[id] ||= @sentry.notes(id).filter_map do |n|
        text = n.dig('data', 'text').to_s
        kind = text[NOTE, 1] or next
        Note.new(kind: kind, text: text, at: self.class.time(n['dateCreated']))
      end
    end

    def idea_for(id)
      ref = @repo_refs[id]
      ref && (ref[:idea] || ref[:card])
    end

    # { issue_id => [PullRef] } from `Sentry-Issue:` lines in PR bodies.
    def pull_refs
      @pull_refs ||= @github.pulls.each_with_object(Hash.new { |h, k| h[k] = [] }) do |pr, refs|
        next if pr['state'] == 'closed' && pr['merged_at'].nil?

        pr.fetch('body').to_s.scan(PR_TRAILER).flatten.flat_map { |s| s.scan(/\d+/) }.uniq.each do |id|
          refs[id] << PullRef.new(number: pr['number'], url: pr['html_url'], state: pr['state'],
                                  merge_sha: pr['merge_commit_sha'], merged_at: self.class.time(pr['merged_at']))
        end
      end
    end

    # Sentry's REST API, the four calls the loop needs. Reads need event:read;
    # notes and resolving need event:write (see docs/agent_workflow.md).
    class SentryApi
      SCOPE_CODES = %w[401 403].freeze
      SCOPE_HINT = ' (token missing a scope? reads need event:read, writes event:write)'
      NETWORK_ERRORS = [SocketError, SystemCallError, IOError, Timeout::Error, OpenSSL::SSL::SSLError,
                        Net::HTTPClientException].freeze

      def self.from_env(env)
        new(token: env.fetch('SENTRY_AUTH_TOKEN'), org: env.fetch('SENTRY_ORG'), project: env.fetch('SENTRY_PROJECT'),
            base_url: env.fetch('SENTRY_URL', 'https://sentry.io'))
      end

      def initialize(token:, org:, project:, base_url:)
        @token = token
        @org = org
        @project = project
        @base = base_url.chomp('/')
      end

      def unresolved(days:)
        query = URI.encode_www_form(query: "is:unresolved lastSeen:-#{days}d", sort: 'freq', limit: 100)
        request(:get, "/api/0/projects/#{@org}/#{@project}/issues/?#{query}").map { |h| Issue.from_api(h) }
      end

      def issue(id) = Issue.from_api(request(:get, issue_path(id)))
      def notes(id) = request(:get, "#{issue_path(id)}notes/")
      def add_note(id, text) = request(:post, "#{issue_path(id)}notes/", text: text)
      def resolve(id) = request(:put, issue_path(id), status: 'resolved')

      private

      def issue_path(id) = "/api/0/organizations/#{@org}/issues/#{Integer(id)}/"

      # Honours https_proxy/no_proxy (Net::HTTP's :ENV default only reads
      # http_proxy), so it works behind an agent sandbox's egress proxy.
      def send_request(uri, req)
        proxy = uri.find_proxy
        Net::HTTP.start(uri.host, uri.port, proxy&.host, proxy&.port, proxy&.user, proxy&.password,
                        use_ssl: uri.scheme == 'https', open_timeout: 10, read_timeout: 30) { |http| http.request(req) }
      rescue *NETWORK_ERRORS => e
        raise Error, "cannot reach #{uri.host} (#{e.class}); is it allowed by the session's network policy?"
      end

      def request(verb, path, body = nil)
        uri = URI("#{@base}#{path}")
        req = { get: Net::HTTP::Get, post: Net::HTTP::Post, put: Net::HTTP::Put }.fetch(verb).new(uri)
        req['Authorization'] = "Bearer #{@token}"
        if body
          req['Content-Type'] = 'application/json'
          req.body = JSON.generate(body)
        end
        res = send_request(uri, req)
        return JSON.parse(res.body.to_s.empty? ? 'null' : res.body) if res.is_a?(Net::HTTPSuccess)

        hint = SCOPE_CODES.include?(res.code) ? SCOPE_HINT : ''
        raise Error, "Sentry #{verb.upcase} #{uri.path} returned #{res.code}#{hint}"
      end
    end

    # GitHub through the gh CLI (already authenticated in agent sessions).
    class GitHubApi
      def self.from_env(env, root:)
        repo = env['GITHUB_REPOSITORY']
        repo ||= begin
          url, = Open3.capture2('git', '-C', root, 'remote', 'get-url', 'origin')
          url[%r{github\.com[:/](.+?/.+?)(?:\.git)?\s*\z}, 1]
        end
        raise ArgumentError, 'cannot tell the GitHub repository; set GITHUB_REPOSITORY=owner/name' unless repo

        new(repo: repo)
      end

      CONTAINS = %w[identical ahead].freeze
      GATE_RUNS = 'status=success&per_page=100' # dispatched or started by a deployment; the title marks a gate

      def initialize(repo:, runner: nil)
        @repo = repo
        @runner = runner || method(:gh)
        @contains = {}
      end

      # Open PRs and the 100 most recently updated closed ones.
      def pulls
        %w[open closed].flat_map do |state|
          call("repos/#{@repo}/pulls?state=#{state}&sort=updated&direction=desc&per_page=100")
        end
      end

      # The earliest successful post-deploy gate (titled with its revision), started after the
      # merge, whose expected revision contains the merge commit.
      def gate_covering(merge_sha, after:)
        runs = call("repos/#{@repo}/actions/workflows/smoke.yml/runs?#{GATE_RUNS}")
        run = runs.fetch('workflow_runs')
                  .select { |r| r['conclusion'] == 'success' && SentrySync.time(r['created_at']) >= after }
                  .sort_by { |r| r['updated_at'] }
                  .find { |r| (rev = r['display_title'].to_s[GATE_TITLE, 1]) && contains?(merge_sha, rev) }
        run && { url: run['html_url'], completed_at: SentrySync.time(run['updated_at']) }
      end

      private

      def contains?(base, head)
        @contains[[base,
                   head]] ||= %w[identical ahead].include?(call("repos/#{@repo}/compare/#{base}...#{head}")['status'])
      rescue Error
        false
      end

      def call(path) = JSON.parse(@runner.call(path))

      def gh(path)
        out, err, status = Open3.capture3('gh', 'api', path)
        raise Error, "gh api #{path.split('?').first} failed: #{err.strip}" unless status.success?

        out
      end
    end
  end
end
