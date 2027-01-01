# frozen_string_literal: true

require 'yaml'
require_relative 'ai_tells'

module AgentLoop
  # Does a blog post or LinkedIn post sound like the ones Scott approved?
  # (Scott, 2026-12-22: the current posts are in his tone and voice, and
  # anything new has to match them.)
  #
  # AiTells refuses phrases. This compares how the text is written: it measures
  # the posts listed in work/announcements/voice_reference.yml, takes the range
  # they cover, adds some room, and names every measure a new text falls
  # outside of. It cannot judge whether a sentence sounds like him; the "blind
  # read" in work/announcements/voice.md is for that.
  #
  #   bin/voice-check            every published post and every unposted draft
  #   bin/voice-check <file>...  these files, with their numbers
  class Voice
    REFERENCE = 'work/announcements/voice_reference.yml'
    POSTS = 'content/blog/*.md'
    DRAFTS = 'work/announcements/20*.md'
    EXIT = { ok: 0, bad: 1, usage: 64 }.freeze
    # Shorter than this and the counts are noise.
    MIN_WORDS = 80

    class Error < StandardError; end

    # One thing we measure. `low` and `high` multiply the smallest and largest
    # value among the approved posts; nil means that side is not checked.
    # `per` says what the value is a share of: a text may be one occurrence
    # past the limit, so one word never decides a short post.
    Measure = Struct.new(:name, :per, :low, :high, :too_low, :too_high, keyword_init: true)

    MEASURES = [
      Measure.new(name: :contractions, per: :words, low: 0.5, high: 1.6,
                  too_low: "few contractions; he writes \"I didn't\" and \"it's\"",
                  too_high: 'contractions in nearly every sentence; that reads as an imitation of casual'),
      Measure.new(name: :contractions_taken, per: nil, low: 0.6, high: nil,
                  too_low: 'spells out "did not", "it is", "I would"; he contracts them'),
      Measure.new(name: :first_person, per: :words, low: 0.6, high: 1.5,
                  too_low: 'hardly any "I" or "my"; he tells what he did and what happened to him',
                  too_high: 'too much "I"; the story is about the problem'),
      Measure.new(name: :second_person, per: :words, low: nil, high: 2.3,
                  too_high: 'talks at the reader ("you", "your"); he shows it beside his own story, no lecturing'),
      Measure.new(name: :numbers, per: :words, low: 0.5, high: nil,
                  too_low: 'few real numbers; he names the count or how long it took'),
      Measure.new(name: :long_words, per: :words, low: nil, high: 1.5,
                  too_high: 'too many different long words; he uses plain ones'),
      Measure.new(name: :adverbs, per: :words, low: nil, high: 1.6,
                  too_high: 'too many -ly adverbs'),
      Measure.new(name: :exclamations, per: :words, low: nil, high: 1, too_high: 'exclamation marks; he uses none'),
      Measure.new(name: :sentence_length, per: nil, low: 0.8, high: 1.3,
                  too_low: 'choppy: the average sentence is much shorter than his',
                  too_high: 'the average sentence is much longer than his'),
      Measure.new(name: :short_sentences, per: :sentences, low: nil, high: 1.3,
                  too_high: 'mostly very short sentences; he mixes short ones with ones that run on')
    ].freeze

    CONTRACTION = /\b(?:\w+n't|\w+'(?:ll|ve|re|d|m)|(?:it|that|there|here|what|who|he|she|let)'s)\b/i
    SPELLED_OUT = /\b(?:(?:do|does|did|is|are|was|were|has|have|had|would|could|should|will)\snot|cannot|
                      I\s(?:am|will|would)|(?:it|that|there)\sis|(?:they|you|we)\sare|
                      # "I had fixed it", but not "I had a test", which has no short form.
                      I\s(?:have|had)\s(?:already\s|never\s|also\s)?(?:\w+ed|been|seen|done|gone|set|had|written)
                    )\b/xi
    NUMBER = /\b(?:\d[\d:,.]*|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|dozen|hundred)\b/i
    SHORT_SENTENCE = 7
    LONG_WORD = 9
    # A LinkedIn post's first line names its topic: "On load testing" (Scott, 2026-12-31).
    TOPIC_LINE = /\A\s*On [^\n]{2,56}[^\s.!?:,;][ \t]*\n[ \t]*\n/

    # The words a reader sees as Scott's: no front matter, notes, headings,
    # images, code, addresses, hashtags, the "Most viewed" list or a LinkedIn
    # post's topic line ("On load testing").
    def self.prose(markdown)
      text = markdown.sub(/\A---\s*\n.*?\n---\s*\n/m, '')
      post = text[/^## Post\s*\n(.*?)(?=^## |\z)/m, 1]
      text = post.sub(TOPIC_LINE, '') if post
      text.sub(/^Most viewed Spot2Fish Engineering Blog posts\s*\n+(?:\d+\..*\n?)+/, '')
          .gsub(/^```.*?^```/m, '').gsub(/!\[[^\]]*\]\([^)]*\)/, '').gsub(/\[([^\]]*)\]\([^)]*\)/, '\1')
          .gsub(/^#+ .*$/, '').gsub(/^(?:#\w+\s*)+$/, '').gsub(/`[^`\n]*`/, 'code').gsub(%r{https?://\S+}, '')
          .tr("\u2019", "'").strip
    end

    # Scott, 2026-12-31: the only date on a post is its own. Posts from before
    # then keep theirs. "May" and "March" need a day, since both are plain words.
    NO_DATES_FROM = '2027-01-01'
    MONTHS = 'January|February|April|June|July|August|September|October|November|December'
    SHORT_MONTHS = 'Jan|Feb|Mar|Apr|Jun|Jul|Aug|Sept?|Oct|Nov|Dec'
    DATE = /\b(?:\d{4}-\d{2}-\d{2}
              |(?:#{MONTHS}|May|March|(?:#{SHORT_MONTHS})\.?)\s\d{1,2}(?:st|nd|rd|th)?\b
              |(?:#{MONTHS})\b
              |Christmas(?:\s(?:Eve|Day))?|New\sYear(?:'s(?:\s(?:Eve|Day))?)?|Thanksgiving|Halloween|Easter
              |Labor\sDay|Memorial\sDay|Independence\sDay|Fourth\sof\sJuly|Valentine's\sDay)/x

    # Scott, 2026-12-31, chose short paragraphs for everything from then on. The
    # posts from before average 2.9 to 3.5 sentences a paragraph, the one he
    # chose 2.3. Lists, quotes and headings don't count.
    TONE_FROM = '2027-01-01'
    PARAGRAPH_SENTENCES = 2.7

    # Sentences in each paragraph of the prose.
    def self.paragraphs(markdown)
      prose(markdown).split(/\n\s*\n/).grep_v(/\A\s*(?:>|-|\d+\.|\|)/)
                     .map { |text| sentence_lengths(text.tr("\n", ' ')).size }.select(&:positive?)
    end

    # What is off about the paragraphs, or nil.
    def self.long_paragraphs(markdown)
      sizes = paragraphs(markdown)
      average = sizes.sum.to_f / [sizes.size, 1].max
      return if average <= PARAGRAPH_SENTENCES

      "long paragraphs: #{average.round(1)} sentences on average, at most #{PARAGRAPH_SENTENCES}; " \
        "he writes one to three (the longest has #{sizes.max})"
    end

    # The rules Scott added for posts dated 2027 and later.
    def self.new_rules(text, date)
      found = []
      named = date >= NO_DATES_FROM ? dates(text) : []
      found << "names a date in the wording: #{named.join(', ')}" if named.any?
      # A post that isn't out yet gets the new tone before it is published.
      return found if date < TONE_FROM || text.match?(/^published: false\s*$/)

      found + [long_paragraphs(text)].compact
    end

    # Every date or holiday in what a reader sees.
    def self.dates(markdown) = shown(markdown).scan(DATE).uniq

    # The prose, headings, title, summary and picture descriptions. Code,
    # addresses and notes don't count.
    def self.shown(markdown)
      front, body = markdown.match(/\A---\s*\n(.*?)\n---\s*\n(.*)\z/m)&.captures || ['', markdown]
      shown = front.lines.grep(/\A(?:title|summary|cover_alt|\s+alt):/).join
      text = shown + (body[/^## Post\s*\n(.*?)(?=^## |\z)/m, 1] || body)
      text.gsub(/^```.*?^```/m, '').gsub(/`[^`\n]*`/, '').gsub(/\]\([^)]*\)/, ']').gsub(%r{https?://\S+}, '')
          .tr("\u2019", "'")
    end

    # { values: { measure => number }, words:, sentences: } for some prose.
    def self.measure(prose)
      words = prose.scan(/[A-Za-z][A-Za-z']*/)
      raise Error, 'no prose to measure' if words.empty?

      lengths = sentence_lengths(prose)
      counts = word_counts(prose, words)
      values = counts.transform_values { |n| 100.0 * n / words.size }
      values[:contractions_taken] = taken(counts[:contractions], prose.scan(SPELLED_OUT).size)
      values[:sentence_length] = lengths.sum.to_f / lengths.size
      values[:short_sentences] = 100.0 * lengths.count { |n| n <= SHORT_SENTENCE } / lengths.size
      { values: values, words: words.size, sentences: lengths.size }
    end

    def self.word_counts(prose, words)
      {
        contractions: prose.scan(CONTRACTION).size,
        first_person: prose.scan(/\b(?:I|me|my|mine|myself)\b/).size,
        second_person: prose.scan(/\b(?:you|your|yours|yourself)\b/i).size,
        numbers: prose.scan(NUMBER).size,
        # Different ones: a post about configuration may say "configuration" a lot.
        long_words: words.map(&:downcase).uniq.count { |w| w.size >= LONG_WORD },
        adverbs: prose.scan(/\b\w{3,}ly\b/).size,
        exclamations: prose.count('!')
      }
    end

    def self.taken(contracted, spelled_out)
      total = contracted + spelled_out
      total.zero? ? 100.0 : 100.0 * contracted / total
    end

    def self.sentence_lengths(prose)
      prose.split(/\n+/).flat_map { |line| line.split(/(?<=[.!?:])["')]*\s+/) }
           .map { |s| s.scan(/[\w'-]+/).size }.select(&:positive?)
    end
    private_class_method :word_counts, :taken, :sentence_lengths

    attr_reader :root

    def initialize(root: File.expand_path('../..', __dir__))
      @root = root
    end

    def reference_paths
      @reference_paths ||= begin
        paths = Array(YAML.safe_load_file(File.join(root, REFERENCE))&.fetch('approved', nil))
        raise Error, "#{REFERENCE} lists no approved posts" if paths.empty?

        paths
      end
    end

    # measure name => [lowest, highest] a new text may have; nil is no limit.
    def limits
      @limits ||= begin
        seen = reference_paths.map { |path| self.class.measure(self.class.prose(read(path)))[:values] }
        MEASURES.to_h do |m|
          values = seen.map { |v| v.fetch(m.name) }
          [m.name, [m.low && (values.min * m.low), m.high && (values.max * m.high)]]
        end
      end
    end

    # What does not sound like the approved posts; empty means it matches.
    def problems(markdown)
      prose = self.class.prose(markdown)
      size = prose.scan(/[A-Za-z][A-Za-z']*/).size
      return ["only #{size} words, too few to compare with the approved posts (min #{MIN_WORDS})"] if size < MIN_WORDS

      measured = self.class.measure(prose)
      MEASURES.filter_map { |m| off(m, measured) }
    end

    def read(path) = File.read(File.expand_path(path, root), encoding: Encoding::UTF_8)

    # Every post in content/blog, and every LinkedIn draft that may still go out.
    def default_paths
      drafts = Dir.glob(DRAFTS, base: root).select { |path| read(path).match?(/^status: (?:draft|approved)\s*$/) }
      (Dir.glob(POSTS, base: root) + drafts).sort
    end

    def self.cli(argv, out: $stdout, voice: new)
      if argv.any? { |arg| arg.start_with?('-') }
        out.puts 'usage: bin/voice-check [file.md ...]'
        return EXIT[:usage]
      end

      paths = argv.empty? ? voice.default_paths : argv
      failed = paths.reject { |path| voice.matches?(path, out, numbers: argv.any?) }
      out.puts "voice-check: #{paths.size - failed.size} of #{paths.size} match the approved posts"
      failed.empty? ? EXIT[:ok] : EXIT[:bad]
    rescue Error, SystemCallError => e
      out.puts "voice-check: #{e.message}"
      EXIT[:bad]
    end

    # Prints one file's result; true when it matches.
    def matches?(path, out, numbers: false)
      text = read(path)
      prose = self.class.prose(text)
      found = problems(text) + AiTells.found(self.class.shown(text), titles: AiTells.blog_titles(root))
      found += self.class.new_rules(text, File.basename(path)[/\A\d{4}-\d\d-\d\d/].to_s)
      out.puts "#{found.empty? ? 'ok  ' : 'FAIL'} #{path}"
      found.each { |problem| out.puts "  - #{problem}" }
      out.puts "  #{summary(prose)}" if numbers
      found.empty?
    end

    private

    def off(measure, measured)
      value = measured[:values].fetch(measure.name)
      low, high = limits.fetch(measure.name)
      slack = measure.per ? 100.0 / measured.fetch(measure.per) : 0
      return describe(measure.too_low, measure, value, low, high) if low && value < low - slack

      describe(measure.too_high, measure, value, low, high) if high && value > high + slack
    end

    def describe(advice, measure, value, low, high)
      "#{advice} (#{measure.name} #{value.round(1)}, approved posts allow #{span(low, high)})"
    end

    def span(low, high)
      return "at least #{low.round(1)}" unless high
      return "at most #{high.round(1)}" unless low

      "#{low.round(1)} to #{high.round(1)}"
    end

    def summary(prose)
      return 'no prose' if prose.empty?

      self.class.measure(prose)[:values].map { |name, value| "#{name} #{value.round(1)}" }.join(', ')
    end
  end
end
