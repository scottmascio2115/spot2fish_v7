# frozen_string_literal: true

require 'date'
require 'json'
require 'net/http'
require 'openssl'
require 'time'
require 'uri'
require 'yaml'
require_relative 'untrusted_text'

module AgentLoop
  # The last stage of the feature loop (docs/agent_workflow.md, step 8d): post
  # the announcer's draft about a feature that is now live for everyone to
  # Scott's LinkedIn profile, through LinkedIn's Posts API.
  #
  #   bin/linkedin-post status            mode, approvals left, pacing, token expiry
  #   bin/linkedin-post check <draft>     the mechanical checks a draft must pass
  #   bin/linkedin-post publish <draft> [--dry-run] [--scott-approved]
  #                                       post it (once), record it in posted.yml;
  #                                       --scott-approved only when Scott said
  #                                       "post it" in the conversation (/announce)
  #   bin/linkedin-post whoami            the member the token belongs to
  #   bin/linkedin-post pages             the company pages that member administers
  #
  # Posts go out as the Spot2Fish company page (Scott, 2026-12-19), never as a
  # person: the author is the `LinkedIn author` Settings row, an
  # urn:li:organization, and posting needs the Community Management API's
  # w_organization_social scope on the token. `bin/linkedin-post pages` lists
  # the pages the token's member administers.
  #
  # Scott's rule (2026-12-19): he approves the first posts (`LinkedIn approvals
  # first` in the Settings table) by merging a `LinkedIn post:` PR that holds
  # the draft with `status: approved`; after that the loop posts by itself.
  # Nothing here ever deletes or edits a post: LinkedIn has no unsend, so the
  # checks run before the one POST, and a source is never posted twice.
  class LinkedIn
    API = 'https://api.linkedin.com'
    # Marketing API version (YYYYMM). LinkedIn keeps each about a year;
    # LINKEDIN_VERSION overrides it when this one sunsets.
    DEFAULT_VERSION = '202611'
    SITE = %r{\Ahttps://www\.spot2fish\.com(/[^\s]*)?\z}
    MAX_CHARS = 2_800 # LinkedIn allows 3,000; leave room for escaping
    EXIT = { ok: 0, bad: 1, wait: 2, blind: 3, usage: 64 }.freeze
    MODES = %w[off approve-first auto].freeze
    STATUSES = %w[draft approved skip posted].freeze

    # Words that make a post read like an ad, and text that must never be
    # public (docs: .claude/agents/announcer.md privacy rules).
    HYPE = /\b(revolutionary|game[- ]?changer|excited to announce|thrilled to announce|disrupt\w*)\b/i
    LEAKS = {
      'coordinates' => /-?\b\d{1,3}\.\d{4,}\b/,
      'email address' => /[\w.+-]+@[\w-]+\.[\w.-]+/,
      'internal host' => %r{\b(localhost|herokuapp\.com|integration-spot2fish|/admin\b)}i,
      'secret-looking text' => /\b(sk-[A-Za-z0-9]{10,}|AKIA[0-9A-Z]{12,}|
                                     (?=[A-Za-z0-9]*\d)(?=[A-Za-z0-9]*[A-Za-z])[A-Za-z0-9]{32,})\b/x,
      'environment variable' => /\b[A-Z][A-Z0-9]*_(KEY|TOKEN|SECRET|PASSWORD)\b/
    }.freeze

    # Characters LinkedIn's "little text" format reserves in `commentary`;
    # unescaped, they cut the post short or fail the request. A `#` that
    # starts a hashtag stays as it is, so hashtags still link.
    RESERVED = /[\\|{}@\[\]()<>*_~]|#(?![[:alnum:]])/

    class Error < StandardError; end

    # Like ReleaseWatch::Http, plus response headers (the new post's id comes
    # back in x-restli-id). Specs inject a fake with the same #call.
    class Http
      NETWORK_ERRORS = [SocketError, SystemCallError, IOError, Timeout::Error, OpenSSL::SSL::SSLError].freeze
      VERBS = { get: Net::HTTP::Get, post: Net::HTTP::Post }.freeze

      def call(method, url, headers: {}, body: nil)
        uri = URI(url)
        req = VERBS.fetch(method).new(uri)
        headers.each { |k, v| req[k] = v }
        req.body = body if body
        proxy = uri.find_proxy
        res = Net::HTTP.start(uri.host, uri.port, proxy&.host, proxy&.port, proxy&.user, proxy&.password,
                              use_ssl: true, open_timeout: 10, read_timeout: 30) { |h| h.request(req) }
        [res.code.to_i, res.body.to_s, res.each_header.to_h]
      rescue *NETWORK_ERRORS => e
        [0, "cannot reach #{uri.host} (#{e.class}); is it allowed by the session's network policy?", {}]
      end
    end

    # A draft file: YAML front matter plus `## Post` (the text that goes out).
    Draft = Struct.new(:path, :meta, :post) do
      def self.read(path)
        text = File.read(path, encoding: Encoding::UTF_8)
        match = text.match(/\A---\s*\n(.*?)\n---\s*\n(.*)\z/m) or raise Error, "#{path}: no front matter"
        meta = YAML.safe_load(match[1], permitted_classes: [Date]) || {}
        post = match[2][/^## Post\s*\n(.*?)(?=^## |\z)/m, 1].to_s.strip
        new(path, meta, post)
      end

      def status = meta['status'].to_s
      def source = meta['source'].to_s
      def link = meta['link'].to_s
    end

    attr_reader :env, :root

    def initialize(env: ENV, http: Http.new, clock: -> { Time.now.utc }, root: Dir.pwd,
                   on_main: ->(path) { on_main?(path) })
      @env = env
      @http = http
      @clock = clock
      @root = root
      @on_main = on_main
    end

    # --- Settings (docs/agent_workflow.md, Scott edits them) ---------------

    def settings
      table = File.read(File.join(root, 'docs/agent_workflow.md'))
      row = ->(name) { table[/^\|\s*#{Regexp.escape(name)}\s*\|\s*([^|\n]+?)\s*\|/, 1].to_s }
      {
        'mode' => row.call('LinkedIn posting')[/\A[\w-]+/].to_s,
        'approvals_first' => row.call('LinkedIn approvals first')[/\d+/].to_i,
        'per_day' => row.call('LinkedIn posts per day')[/\d+/].to_i,
        'per_week' => row.call('LinkedIn posts per week')[/\d+/].to_i,
        'token_expires' => row.call('LinkedIn token expires')[/\d{4}-\d{2}-\d{2}/],
        'author' => row.call('LinkedIn author')[/urn:li:organization:\d+/].to_s
      }
    end

    def posted
      path = posted_path
      File.exist?(path) ? Array(YAML.safe_load_file(path, permitted_classes: [Date, Time])) : []
    end

    # Posts by the configured page only: approvals, pacing and "posted before"
    # are per page (the first post went to Scott's profile by mistake and
    # still counts for nothing here).
    def page_posts(author = settings['author']) = posted.select { |p| p['author'] == author }

    def status
      s = settings
      log = page_posts(s['author'])
      now = @clock.call
      days_left = s['token_expires'] && (Date.parse(s['token_expires']) - now.to_date).to_i
      {
        'mode' => s['mode'],
        'author' => s['author'].empty? ? nil : s['author'],
        'approvals_left' => [s['approvals_first'] - log.size, 0].max,
        'posted' => log.size,
        'posted_today' => recent(log, now, 1),
        'posted_this_week' => recent(log, now, 7),
        'token_days_left' => days_left,
        'token_warning' => token_warning(days_left)
      }
    end

    # --- Checks -------------------------------------------------------------

    # Problems that stop a draft from going out. Empty means it may post.
    def problems(draft, require_approved: true)
      text = draft.post
      out = []
      out << 'status must be approved' if require_approved && draft.status != 'approved'
      out << "status #{draft.status.inspect} unknown" unless STATUSES.include?(draft.status)
      out << 'no source in front matter' if draft.source.empty?
      out << '## Post is empty' if text.empty?
      out << "post is #{text.size} characters (max #{MAX_CHARS})" if text.size > MAX_CHARS
      out << 'link must be an https://www.spot2fish.com page' unless SITE.match?(draft.link)
      out << 'post must mention spot2fish' unless text.match?(/spot2fish/i)
      out << "hype words: #{text.scan(HYPE).flatten.uniq.join(', ')}" if text.match?(HYPE)
      LEAKS.each { |name, re| out << "looks like it contains #{name}" if text.match?(re) }
      suspects = UntrustedText.suspects(text)
      out << "untrusted-text tripwire: #{suspects.join(', ')}" if suspects.any?
      hashtags = text.scan(/(?<![[:alnum:]])#[[:alnum:]]+/).size
      out << "#{hashtags} hashtags (max 5)" if hashtags > 5
      out
    end

    # --- Publish --------------------------------------------------------------

    # scott_approved: Scott said "post it" in the conversation (the /announce
    # skill only); otherwise his approval is merging the draft to main.
    def publish(path, dry_run: false, scott_approved: false)
      draft = Draft.read(path)
      bad = problems(draft)
      return verdict('refused', 'problems' => bad) if bad.any?

      s = status
      return verdict('refused', 'problems' => ['LinkedIn posting is off']) if s['mode'] == 'off'
      unless MODES.include?(s['mode'])
        return verdict('refused', 'problems' => ["unknown LinkedIn posting mode #{s['mode'].inspect}"])
      end
      if s['author'].nil?
        return verdict('refused', 'problems' => ['set `LinkedIn author` to the Spot2Fish page ' \
                                                 '(urn:li:organization:<id>, from bin/linkedin-post pages)'])
      end
      return verdict('posted', 'note' => 'already posted', 'source' => draft.source) if posted_source?(draft.source)

      needs_scott = s['mode'] == 'approve-first' && s['approvals_left'].positive?
      if needs_scott && !(draft.meta['approved_by'] == 'scott' && (scott_approved || @on_main.call(path)))
        return verdict('needs_scott', 'note' => "Scott approves the first posts (#{s['approvals_left']} left): " \
                                                'open a `LinkedIn post:` PR with this draft for him to merge')
      end

      settings_limits = settings
      if settings_limits['per_day'].positive? && s['posted_today'] >= settings_limits['per_day']
        return verdict('wait', 'note' => 'daily post limit reached; try tomorrow')
      end
      if settings_limits['per_week'].positive? && s['posted_this_week'] >= settings_limits['per_week']
        return verdict('wait', 'note' => 'weekly post limit reached')
      end
      return verdict('blind', 'note' => 'LinkedIn token expired: Scott runs bin/linkedin-auth') if token_expired?(s)

      body = payload(draft, author: s['author'])
      return verdict('dry_run', 'payload' => body) if dry_run

      code, resp, headers = request(:post, '/rest/posts', JSON.generate(body))
      raise Error, "LinkedIn answered #{code}: #{resp[0, 300]}" unless code == 201

      urn = headers['x-restli-id'] || headers['X-RestLi-Id']
      record(draft, urn)
      verdict('posted', 'urn' => urn, 'url' => urn && "https://www.linkedin.com/feed/update/#{urn}/")
    end

    def whoami
      code, body, = request(:get, '/v2/userinfo')
      raise Error, "LinkedIn answered #{code}: #{body[0, 200]}" unless code == 200

      { 'member' => "urn:li:person:#{JSON.parse(body).fetch('sub')}" }
    end

    def pages
      code, body, = request(:get, '/rest/organizationAcls?q=roleAssignee&role=ADMINISTRATOR&state=APPROVED')
      unless code == 200
        raise Error, "LinkedIn answered #{code}: #{body[0, 200]} (the token needs r_organization_admin, " \
                     'from the Community Management API)'
      end

      { 'pages' => JSON.parse(body).fetch('elements', []).map { |e| e['organization'] || e['organizationTarget'] } }
    end

    def payload(draft, author:)
      {
        'author' => author,
        'commentary' => escape(draft.post),
        'visibility' => 'PUBLIC',
        'distribution' => { 'feedDistribution' => 'MAIN_FEED', 'targetEntities' => [],
                            'thirdPartyDistributionChannels' => [] },
        'content' => { 'article' => {
          'source' => draft.link,
          'title' => draft.meta['link_title'].to_s.strip.then { |t| t.empty? ? 'Spot2Fish' : t[0, 200] },
          'description' => draft.meta['link_description'].to_s.strip[0, 250]
        }.reject { |_, v| v.empty? } },
        'lifecycleState' => 'PUBLISHED',
        'isReshareDisabledByAuthor' => false
      }
    end

    def escape(text) = text.gsub(RESERVED) { |c| "\\#{c}" }

    # --- CLI ------------------------------------------------------------------

    def self.cli(argv, out: $stdout, poster: new)
      command = argv.shift
      dry_run = !argv.delete('--dry-run').nil?
      scott_approved = !argv.delete('--scott-approved').nil?
      result =
        case command
        when 'status' then poster.status
        when 'check'
          draft = Draft.read(argv.fetch(0))
          bad = poster.problems(draft, require_approved: false)
          { 'verdict' => bad.empty? ? 'ok' : 'refused', 'problems' => bad }
        when 'publish' then poster.publish(argv.fetch(0), dry_run: dry_run, scott_approved: scott_approved)
        when 'whoami' then poster.whoami
        when 'pages' then poster.pages
        else
          out.puts 'usage: bin/linkedin-post status | check <draft> | ' \
                   'publish <draft> [--dry-run] [--scott-approved] | whoami | pages'
          return EXIT[:usage]
        end
      out.puts JSON.pretty_generate(result)
      exit_code(result)
    rescue Error, IndexError => e
      out.puts JSON.pretty_generate('verdict' => 'error', 'error' => e.message)
      EXIT[:bad]
    end

    def self.exit_code(result)
      case result['verdict']
      when nil, 'ok', 'posted', 'dry_run' then EXIT[:ok]
      when 'wait', 'needs_scott' then EXIT[:wait]
      when 'blind' then EXIT[:blind]
      else EXIT[:bad]
      end
    end

    private

    def posted_path = File.join(root, 'work/announcements/posted.yml')

    def posted_source?(source) = page_posts.any? { |p| p['source'] == source }

    def recent(log, now, days)
      log.count { |p| (now - Time.parse(p['posted_at'].to_s)) < days * 86_400 }
    end

    def token_warning(days_left)
      return 'set `LinkedIn token expires` in the Settings table' if days_left.nil?
      return 'expired: Scott runs bin/linkedin-auth' if days_left.negative?

      'expires within 7 days: ask Scott to run bin/linkedin-auth' if days_left <= 7
    end

    def token_expired?(status) = status['token_days_left']&.negative?

    # The token is normally a network secret the sandbox proxy adds to
    # requests for api.linkedin.com; LINKEDIN_ACCESS_TOKEN is the fallback
    # for a machine without that proxy. The placeholder is replaced by it.
    def request(method, path, body = nil)
      token = env['LINKEDIN_ACCESS_TOKEN'].to_s
      token = 'proxy-supplied' if token.empty?
      headers = { 'Authorization' => "Bearer #{token}",
                  'LinkedIn-Version' => env.fetch('LINKEDIN_VERSION', DEFAULT_VERSION),
                  'X-Restli-Protocol-Version' => '2.0.0', 'Content-Type' => 'application/json' }
      code, resp, resp_headers = @http.call(method, "#{API}#{path}", headers: headers, body: body)
      [code, resp, (resp_headers || {}).transform_keys(&:downcase)]
    end

    def record(draft, urn)
      log = posted << { 'source' => draft.source, 'draft' => relative(draft.path), 'author' => settings['author'],
                        'urn' => urn, 'posted_at' => @clock.call.iso8601 }
      File.write(posted_path, YAML.dump(log))
      text = File.read(draft.path)
      File.write(draft.path, text.sub(/^status:\s*approved\b.*$/, "status: posted\nurn: #{urn}"))
    end

    def relative(path) = File.expand_path(path).delete_prefix("#{File.expand_path(root)}/")

    def verdict(state, details = {}) = { 'verdict' => state }.merge(details).merge('at' => @clock.call.iso8601)

    # Scott's approval is his merge: the draft, byte for byte, is on main.
    def on_main?(path)
      rel = relative(path)
      system('git', '-C', root, 'fetch', '--quiet', 'origin', 'main', out: File::NULL, err: File::NULL)
      shown = IO.popen(['git', '-C', root, 'show', "origin/main:#{rel}"], err: File::NULL, &:read)
      $?.success? && shown == File.read(path) # rubocop:disable Style/SpecialGlobalVars
    end
  end
end
