# frozen_string_literal: true

require 'date'
require 'json'
require 'net/http'
require 'openssl'
require 'time'
require 'uri'
require 'yaml'
require_relative 'ai_tells'
require_relative 'untrusted_text'
require_relative 'voice'

module AgentLoop
  # Posts an announcer draft, with its screenshots, to Scott's personal
  # LinkedIn profile through LinkedIn's Posts and Images APIs, only after
  # Scott said "post it" in the conversation. It is NOT part of the feature
  # loop (Scott, 2026-12-19: nothing autonomous may post from his account); it
  # lives here for the shared tripwire code. Callers: the /announce skill and
  # the blog-post skill (work/announcements/README.md).
  #
  #   bin/linkedin-post status            pacing and token expiry
  #   bin/linkedin-post check <draft>     the mechanical checks a draft must pass
  #   bin/linkedin-post publish <draft> --scott-approved [--dry-run]
  #                                       upload the images, post once, record it
  #   bin/linkedin-post whoami            the member the token posts as
  #
  # Nothing here ever deletes or edits a post: LinkedIn has no unsend, so the
  # checks run before the one POST, and a draft source is never posted twice.
  class LinkedIn
    API = 'https://api.linkedin.com'
    # Marketing API version (YYYYMM). LinkedIn keeps each about a year;
    # LINKEDIN_VERSION overrides it when this one sunsets.
    DEFAULT_VERSION = '202611'
    SITE = %r{https://www\.spot2fish\.com(/[^\s)]*)?}
    MAX_CHARS = 2_800 # LinkedIn allows 3,000; leave room for escaping
    MAX_IMAGES = 9
    IMAGE_TYPES = { '.png' => 'image/png', '.jpg' => 'image/jpeg', '.jpeg' => 'image/jpeg' }.freeze
    MAX_IMAGE_BYTES = 8 * 1024 * 1024
    EXIT = { ok: 0, bad: 1, wait: 2, blind: 3, usage: 64 }.freeze
    STATUSES = %w[draft approved skip posted].freeze

    # Words that make a post read like an ad (Scott wants professional and
    # modest), and text that must never be public (announcer privacy rules).
    HYPE = /\b(revolutionary|game[- ]?changer|excited to announce|thrilled to announce|disrupt\w*|
               cutting[- ]edge|world[- ]class|10x|crushing it|insane(ly)?|mind[- ]blowing)\b/xi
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

    # JSON-or-bytes over HTTPS that honours https_proxy, returning response
    # headers too (the new post's id comes back in x-restli-id). Specs inject
    # a fake with the same #call.
    class Http
      NETWORK_ERRORS = [SocketError, SystemCallError, IOError, Timeout::Error, OpenSSL::SSL::SSLError].freeze
      VERBS = { get: Net::HTTP::Get, post: Net::HTTP::Post, put: Net::HTTP::Put }.freeze

      def call(method, url, headers: {}, body: nil)
        uri = URI(url)
        req = VERBS.fetch(method).new(uri)
        headers.each { |k, v| req[k] = v }
        req.body = body if body
        proxy = uri.find_proxy
        res = Net::HTTP.start(uri.host, uri.port, proxy&.host, proxy&.port, proxy&.user, proxy&.password,
                              use_ssl: true, open_timeout: 10, read_timeout: 60) { |h| h.request(req) }
        [res.code.to_i, res.body.to_s, res.each_header.to_h]
      rescue *NETWORK_ERRORS => e
        [0, "cannot reach #{uri.host} (#{e.class}); is it allowed by the session's network policy?", {}]
      end
    end

    # A draft file: YAML front matter plus `## Post` (the text that goes out).
    # `images:` lists screenshots (paths from the repo root, with alt text).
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

      def images
        Array(meta['images']).map do |i|
          i.is_a?(Hash) ? { 'path' => i['path'].to_s, 'alt' => i['alt'].to_s } : { 'path' => i.to_s, 'alt' => '' }
        end
      end
    end

    attr_reader :env, :root, :voice

    def initialize(env: ENV, http: Http.new, clock: -> { Time.now.utc }, root: Dir.pwd, voice: Voice.new)
      @env = env
      @http = http
      @clock = clock
      @root = root
      @voice = voice
    end

    # work/announcements/settings.yml (Scott edits it).
    def settings
      path = File.join(root, 'work/announcements/settings.yml')
      raw = File.exist?(path) ? (YAML.safe_load_file(path, permitted_classes: [Date]) || {}) : {}
      {
        'per_day' => raw.fetch('posts_per_day', 1).to_i,
        'per_week' => raw.fetch('posts_per_week', 1).to_i,
        'token_expires' => raw['token_expires']&.to_s,
        'hashtags' => raw['hashtags'] || {}
      }
    end

    def posted
      path = posted_path
      File.exist?(path) ? Array(YAML.safe_load_file(path, permitted_classes: [Date, Time])) : []
    end

    def status
      s = settings
      log = posted
      now = @clock.call
      days_left = s['token_expires'] && (Date.parse(s['token_expires']) - now.to_date).to_i
      {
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
      if require_approved && !(draft.status == 'approved' && draft.meta['approved_by'] == 'scott')
        out << 'needs status: approved and approved_by: scott'
      end
      out << "status #{draft.status.inspect} unknown" unless STATUSES.include?(draft.status)
      out << 'no source in front matter' if draft.source.empty?
      out << '## Post is empty' if text.empty?
      unless text.empty? || Voice::TOPIC_LINE.match?(text)
        out << 'must open with its topic on a line of its own, like "On load testing" ' \
               '(60 characters at most, no period, then a blank line)'
      end
      out << "post is #{text.size} characters (max #{MAX_CHARS})" if text.size > MAX_CHARS
      out << 'post must link a https://www.spot2fish.com page' unless SITE.match?(text)
      out << 'post must mention spot2fish' unless text.match?(/spot2fish/i)
      out << "hype words: #{text.scan(HYPE).map { |m| Array(m).first }.uniq.join(', ')}" if text.match?(HYPE)
      LEAKS.each { |name, re| out << "looks like it contains #{name}" if text.match?(re) }
      tells = AiTells.found(text, titles: AiTells.blog_titles(root))
      tells.each { |tell| out << "reads as AI-written (work/announcements/voice.md): #{tell}" }
      voice.problems("## Post\n\n#{text}").each { |p| out << "does not match Scott's voice (bin/voice-check): #{p}" }
      out << Voice.long_paragraphs(text) if Voice.long_paragraphs(text)
      dates = Voice.dates(text)
      out << "names a date in the wording: #{dates.join(', ')}" if dates.any?
      suspects = UntrustedText.suspects(text)
      out << "untrusted-text tripwire: #{suspects.join(', ')}" if suspects.any?
      out.concat(hashtag_problems(text))
      out.concat(image_problems(draft))
    end

    # --- Publish --------------------------------------------------------------

    # scott_approved: Scott said "post it" about this draft in the
    # conversation. Without it nothing is posted, whoever runs this.
    def publish(path, dry_run: false, scott_approved: false)
      unless scott_approved
        return verdict('needs_scott', 'note' => 'only Scott\'s "post it" in the conversation posts: ' \
                                                'show him the draft, then run with --scott-approved')
      end

      draft = Draft.read(path)
      bad = problems(draft)
      return verdict('refused', 'problems' => bad) if bad.any?
      return verdict('posted', 'note' => 'already posted', 'source' => draft.source) if posted_source?(draft.source)

      wait = pacing
      return wait if wait

      author = author_urn
      if dry_run
        return verdict('dry_run', 'payload' => payload(draft, author: author, image_ids: draft.images.map do
          'urn:li:image:dry-run'
        end))
      end

      body = payload(draft, author: author, image_ids: draft.images.map { |i| upload(i['path'], author) })
      code, resp, headers = request(:post, '/rest/posts', JSON.generate(body))
      raise Error, "LinkedIn answered #{code}: #{resp[0, 300]}" unless code == 201

      urn = headers['x-restli-id']
      record(draft, urn)
      verdict('posted', 'urn' => urn, 'url' => urn && "https://www.linkedin.com/feed/update/#{urn}/")
    end

    def whoami
      code, body, = request(:get, '/v2/userinfo')
      raise Error, "LinkedIn answered #{code}: #{body[0, 200]}" unless code == 200

      { 'author' => "urn:li:person:#{JSON.parse(body).fetch('sub')}" }
    end

    # One image: content.media; two or more: content.multiImage (LinkedIn's
    # minimum for that is 2). Links live in the text, since a post holds
    # either images or a link card, not both.
    def payload(draft, author:, image_ids:)
      body = {
        'author' => author,
        'commentary' => escape(draft.post),
        'visibility' => 'PUBLIC',
        'distribution' => { 'feedDistribution' => 'MAIN_FEED', 'targetEntities' => [],
                            'thirdPartyDistributionChannels' => [] },
        'lifecycleState' => 'PUBLISHED',
        'isReshareDisabledByAuthor' => false
      }
      images = image_ids.zip(draft.images).map { |id, img| { 'id' => id, 'altText' => img['alt'][0, 300] } }
      body['content'] = images.size == 1 ? { 'media' => images.first } : { 'multiImage' => { 'images' => images } }
      body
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
          bad = poster.problems(Draft.read(argv.fetch(0)), require_approved: false)
          { 'verdict' => bad.empty? ? 'ok' : 'refused', 'problems' => bad }
        when 'publish' then poster.publish(argv.fetch(0), dry_run: dry_run, scott_approved: scott_approved)
        when 'whoami' then poster.whoami
        else
          out.puts 'usage: bin/linkedin-post status | check <draft> | ' \
                   'publish <draft> --scott-approved [--dry-run] | whoami'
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

    def posted_source?(source) = posted.any? { |p| p['source'] == source }

    # One topic, then the tags every post carries, on the last line and nowhere else.
    def hashtag_problems(text)
      always, topics = settings['hashtags'].values_at('always', 'topics').map { |tags| Array(tags) }
      tags = text.scan(/(?<![[:alnum:]])#[[:alnum:]]+/)
      return [] if topics.include?(tags.first) && tags.drop(1) == always && text.lines.last.split == tags

      ["must end with one topic hashtag and then #{always.join(' ')} on the last line, and no other hashtags " \
       "(topics in work/announcements/settings.yml: #{topics.join(' ')})"]
    end

    def image_problems(draft)
      imgs = draft.images
      return ['needs at least one screenshot under images:'] if imgs.empty?
      return ["#{imgs.size} images (max #{MAX_IMAGES})"] if imgs.size > MAX_IMAGES

      imgs.flat_map do |img|
        file = File.join(root, img['path'])
        next ["image #{img['path']} not found"] unless File.file?(file)
        next ["image #{img['path']} must be PNG or JPG"] unless IMAGE_TYPES.key?(File.extname(file).downcase)
        next ["image #{img['path']} is over 8 MB"] if File.size(file) > MAX_IMAGE_BYTES

        img['alt'].strip.empty? ? ["image #{img['path']} needs alt text"] : []
      end
    end

    # Images API: initializeUpload gives an upload URL and the image URN; the
    # bytes go to that URL with a PUT.
    def upload(rel, author)
      init = JSON.generate('initializeUploadRequest' => { 'owner' => author })
      code, body, = request(:post, '/rest/images?action=initializeUpload', init)
      raise Error, "LinkedIn image init answered #{code}: #{body[0, 200]}" unless code == 200

      value = JSON.parse(body).fetch('value')
      file = File.join(root, rel)
      code, body, = @http.call(:put, value.fetch('uploadUrl'),
                               headers: { 'Authorization' => "Bearer #{token}",
                                          'Content-Type' => IMAGE_TYPES.fetch(File.extname(file).downcase) },
                               body: File.binread(file))
      raise Error, "LinkedIn image upload answered #{code}: #{body.to_s[0, 200]}" unless (200..299).cover?(code)

      value.fetch('image')
    end

    def pacing
      s = settings
      st = status
      if s['per_day'].positive? && st['posted_today'] >= s['per_day']
        return verdict('wait',
                       'note' => 'daily post limit reached')
      end
      if s['per_week'].positive? && st['posted_this_week'] >= s['per_week']
        return verdict('wait',
                       'note' => 'weekly post limit reached')
      end

      return unless st['token_days_left']&.negative?

      verdict('blind',
              'note' => 'LinkedIn token expired: Scott runs bin/linkedin-auth')
    end

    def recent(log, now, days)
      # Whole days in Eastern Time (winter offset is close enough for pacing), so
      # last Tuesday's 8 AM post doesn't block this Tuesday's.
      today = eastern_date(now)
      log.count { |p| (today - eastern_date(Time.parse(p['posted_at'].to_s))) < days }
    end

    def eastern_date(time) = time.getlocal('-05:00').to_date

    def token_warning(days_left)
      return 'set token_expires in work/announcements/settings.yml' if days_left.nil?
      return 'expired: Scott runs bin/linkedin-auth' if days_left.negative?

      'expires within 7 days: ask Scott to run bin/linkedin-auth' if days_left <= 7
    end

    def author_urn = env['LINKEDIN_AUTHOR_URN'].to_s.empty? ? whoami['author'] : env['LINKEDIN_AUTHOR_URN']

    # LINKEDIN_ACCESS_TOKEN in the cloud environment, or a network secret the
    # sandbox proxy adds for LinkedIn's hosts (then this placeholder is replaced).
    def token = env['LINKEDIN_ACCESS_TOKEN'].to_s.then { |t| t.empty? ? 'proxy-supplied' : t }

    def request(method, path, body = nil)
      headers = { 'Authorization' => "Bearer #{token}",
                  'LinkedIn-Version' => env.fetch('LINKEDIN_VERSION', DEFAULT_VERSION),
                  'X-Restli-Protocol-Version' => '2.0.0', 'Content-Type' => 'application/json' }
      code, resp, resp_headers = @http.call(method, "#{API}#{path}", headers: headers, body: body)
      [code, resp, (resp_headers || {}).transform_keys(&:downcase)]
    end

    def record(draft, urn)
      log = posted << { 'source' => draft.source, 'draft' => relative(draft.path), 'urn' => urn,
                        'posted_at' => @clock.call.iso8601 }
      File.write(posted_path, YAML.dump(log))
      text = File.read(draft.path)
      File.write(draft.path, text.sub(/^status:\s*approved\b.*$/, "status: posted\nurn: #{urn}"))
    end

    def relative(path) = File.expand_path(path).delete_prefix("#{File.expand_path(root)}/")

    def verdict(state, details = {}) = { 'verdict' => state }.merge(details).merge('at' => @clock.call.iso8601)
  end
end
