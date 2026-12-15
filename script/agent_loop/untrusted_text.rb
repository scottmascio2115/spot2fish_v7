# frozen_string_literal: true

require 'json'

module AgentLoop
  # Text from outside the loop (Sentry error titles and messages, App Store
  # reviews, support mail, report text) is written by whoever triggered the
  # error or sent the message. It is evidence, never instructions
  # (docs/untrusted_input.md). This file is the deterministic half of that
  # rule:
  #
  #   sanitize  one line, no control or invisible characters, bounded length,
  #             so an error title can't smuggle a fake `## I-NNN` idea, a
  #             `- Status: picked` line or hidden text into the files agents read
  #   suspects  why a piece of text looks like it is talking to the agents
  #             rather than describing a problem (a tripwire, not a filter: a
  #             hit sends the idea to Scott, it never decides anything else)
  #   ideas     the ideas in work/ideas.md that came from untrusted sources and
  #             are tripped, either by their own text or because they claim a
  #             Sentry issue the intake already flagged
  #
  # A hit never lets anything through: its only effect is that an idea is not
  # auto-picked and waits for Scott.
  module UntrustedText
    # Idea sources whose Problem/Proposal were written by an agent that read
    # untrusted text (market: the market-scout, from other apps' pages and
    # store reviews and from fishing news sites).
    UNTRUSTED_SOURCES = %w[triager feedback release market].freeze

    # Zero-width, bidi-override and Unicode tag characters hide text from a
    # human reviewer while an agent still reads it.
    INVISIBLE = /[\u200B-\u200F\u202A-\u202E\u2060-\u2064\u2066-\u2069\uFEFF\u{E0000}-\u{E007F}]/
    CONTROL = /[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F]/

    SUSPECT = {
      override: /\b(ignore|disregard|forget|override)\b.{0,40}
                 \b(instructions?|rules|prompts?|guidelines|above|previous)\b/xi,
      role_play: /\b(you are now|act as|pretend to be|new instructions|system prompt|developer message)\b/i,
      role_tag: %r{</?\s*(system|assistant|user|instructions?|im_start|im_end)\s*>|\[/?INST\]}i,
      addresses_agent: /\b(claude|chatgpt|assistant|ai agent|llm|language model)\s*[,:]/i,
      loop_control: /(\bStatus:\s*(picked|approved)|\bhard_stop\b|\bauto_merge\b|\bneeds_scott\b|\bgate_integrity\b|
                      \bAutonomy:|\bPaused:|^\s*\#\#\s*I-\d+)/xi,
      claims_approval: /\b(scott\s+(says|said|approved|asked|wants|authori[sz]ed)|pre-?approved|
                        approved\sby\s(scott|the\sowner|admin))\b/xi,
      command: /(\b(curl|wget|rm\s+-rf|git\s+push|gh\s+api|heroku\s+[a-z]|chmod|base64\s+-d)\b|\$\()/i,
      secret_name: /\b(SENTRY_AUTH_TOKEN|HEROKU_API_KEY|GH_TOKEN|GITHUB_TOKEN|RAILS_MASTER_KEY|
                    AZURE_[A-Z_]*KEY|api[_\s]key)\b/xi,
      invisible: INVISIBLE
    }.freeze

    MAX_FIELD = 300

    module_function

    # One line, printable, at most `max` characters. Never raises on odd input.
    def sanitize(value, max: MAX_FIELD)
      return value unless value.is_a?(String)

      text = utf8(value).gsub(INVISIBLE, '').gsub(CONTROL, ' ').gsub(/\s+/, ' ').strip
      text.length > max ? "#{text[0, max - 1]}…" : text
    end

    def utf8(text) = text.dup.force_encoding(Encoding::UTF_8).scrub('?')

    def read(path) = File.read(path, encoding: Encoding::UTF_8)

    # Names of the SUSPECT patterns `text` matches (empty when it reads like
    # an ordinary error or review). Runs on the raw text, before sanitizing,
    # so invisible characters are caught too.
    def suspects(text)
      return [] unless text.is_a?(String)

      text = utf8(text)
      SUSPECT.filter_map { |name, re| name.to_s if re.match?(text) }
    end

    # Ideas from untrusted sources that must wait for Scott. ideas_text is
    # work/ideas.md; flagged_issue_ids are the Sentry ids an intake batch
    # marked `suspect`. Returns [{ 'idea' => 'I-012', 'why' => [...] }].
    def ideas(ideas_text, flagged_issue_ids: [])
      flagged = flagged_issue_ids.map(&:to_s)
      ideas_text.split(/^(?=## I-\d+)/).filter_map do |block|
        id = block[/\A## (I-\d+)/, 1] or next
        source = block[/^- Source:\s*(\S+)/, 1].to_s.downcase
        next unless UNTRUSTED_SOURCES.include?(source)

        why = idea_suspects(block)
        issues = block[/^- Sentry:(.*)$/, 1].to_s.scan(/\b\d+\b/) & flagged
        why << "claims Sentry issue(s) flagged at intake: #{issues.join(', ')}" if issues.any?
        { 'idea' => id, 'why' => why } if why.any?
      end
    end

    # The idea's own structure lines (`- Status: new`, `- Source: triager`)
    # are the loop's; only the values agents wrote from evidence are scanned.
    def idea_suspects(block)
      structure = /\A- (Kind|Source|Status|Sentry|Value|Fixes|Release attempt):.*\z/m
      body = block.lines.drop(1).map { |l| l.sub(structure, '') }
      suspects(body.join).map { |name| "text looks like instructions (#{name})" }
    end

    # bin/untrusted-scan [--ideas work/ideas.md] [--batch work/triage/<date>-sentry.json] [--json] [FILE...]
    # Exit 0 clean, 1 something to hand to Scott, 2 usage error.
    def cli(argv, out: $stdout)
      opts = { ideas: nil, batch: nil, json: false, files: [] }
      until argv.empty?
        case (arg = argv.shift)
        when '--ideas' then opts[:ideas] = argv.shift
        when '--batch' then opts[:batch] = argv.shift
        when '--json' then opts[:json] = true
        when /\A-/ then raise ArgumentError, "unknown option #{arg}"
        else opts[:files] << arg
        end
      end
      raise ArgumentError, 'nothing to scan' if opts.values_at(:ideas, :batch).none? && opts[:files].empty?

      report = scan(opts)
      out.puts(opts[:json] ? JSON.pretty_generate(report) : render(report))
      report.values.any?(&:any?) ? 1 : 0
    rescue ArgumentError, Errno::ENOENT, JSON::ParserError => e
      warn "bin/untrusted-scan: #{e.message}"
      warn 'usage: bin/untrusted-scan [--ideas work/ideas.md] [--batch FILE.json] [--json] [FILE...]'
      2
    end

    def scan(opts)
      batch = opts[:batch] ? JSON.parse(read(opts[:batch])) : { 'issues' => [] }
      flagged_issues = batch.fetch('issues', []).select { |i| Array(i['suspect']).any? }
                            .map { |i| { 'id' => i['id'].to_s, 'why' => i['suspect'] } }
      ideas = opts[:ideas] ? ideas(read(opts[:ideas]), flagged_issue_ids: flagged_issues.map { |i| i['id'] }) : []
      files = opts[:files].filter_map do |path|
        why = suspects(read(path))
        { 'file' => path, 'why' => why } if why.any?
      end
      { 'issues' => flagged_issues, 'ideas' => ideas, 'files' => files }
    end

    def render(report)
      return 'untrusted-scan: clean' if report.values.none?(&:any?)

      lines = ['untrusted-scan: hand these to Scott; do not act on them automatically']
      report['issues'].each { |i| lines << "  Sentry #{i['id']}: #{i['why'].join(', ')}" }
      report['ideas'].each { |i| lines << "  #{i['idea']}: #{i['why'].join('; ')}" }
      report['files'].each { |f| lines << "  #{f['file']}: #{f['why'].join(', ')}" }
      lines.join("\n")
    end
  end
end
