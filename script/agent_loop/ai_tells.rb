# frozen_string_literal: true

require 'date'
require 'yaml'

module AgentLoop
  # What Scott's blog posts and LinkedIn posts must never contain: phrases that
  # make writing read as machine-written (Scott, 2026-12-20: posts must read as
  # his own) and any mention of his employer or work computer. bin/linkedin-post
  # check and the blog spec refuse any draft that has one. The voice guide
  # (work/announcements/voice.md) explains what to write instead.
  module AiTells
    PATTERNS = {
      'em dash' => /—/,
      'stock AI word' => /\b(delve|delving|tapestry|testament\sto|realm|seamless(?:ly)?|robust|leverag\w*|
                           elevat\w*|unlock\w*|supercharg\w*|harness\w*|landscape|ever[-\s]evolving|
                           paradigm|synergy|holistic|pivotal|meticulous\w*|underscore\w*)\b/xi,
      'stock AI phrase' => /\b(here['’]s\sthe\sthing|let\sthat\ssink\sin|in\stoday['’]s|deep\sdive|game[-\s]?changer|
                             buckle\sup|spoiler\salert|the\sresult\?|the\skicker|at\sthe\send\sof\sthe\sday|
                             it['’]s\snot\sjust|not\sonly\s.{1,60}\sbut\salso|in\sconclusion|navigat\w+\sthe)/xi,
      # Scott (2026-12-20): never his employer or his work computer.
      'mention of Scott\'s employer or work computer' =>
        /\b(cover\s?my\s?meds|CMM|work\s(computer|laptop|machine)|day\sjob|my\semployer)\b/i,
      'hype emoji' => /[\u{1F680}\u2728\u{1F525}\u{1F4A1}]/
    }.freeze

    # Scott words his own titles, so the stock words and phrases don't apply to
    # one that is quoted whole (post 5 is "Part 2: A deep dive into ..."). The
    # employer rule and the rest still do.
    TITLE_EXEMPT = ['stock AI word', 'stock AI phrase'].freeze
    POSTS = 'content/blog/*.md'

    def self.found(text, titles: [])
      # Longest first, so a title inside another one can't break it up. A word
      # stays in its place, so the text on either side isn't joined.
      untitled = titles.sort_by { |title| -title.size }.reduce(text) { |rest, title| rest.gsub(title, 'Title') }
      PATTERNS.filter_map do |name, re|
        checked = TITLE_EXEMPT.include?(name) ? untitled : text
        "#{name}: #{checked.scan(re).flatten.compact.first || checked[re]}" if checked.match?(re)
      end
    end

    # The titles of the posts in content/blog.
    def self.blog_titles(root)
      Dir.glob(POSTS, base: root).filter_map do |path|
        front = File.read(File.join(root, path), encoding: Encoding::UTF_8)[/\A---\s*\n(.*?)\n---\s*\n/m, 1]
        front && YAML.safe_load(front, permitted_classes: [Date])['title']&.to_s
      end
    end
  end
end
