# frozen_string_literal: true

module AgentLoop
  # Phrases that make writing read as machine-written. Scott (2026-12-20) wants
  # his blog posts and LinkedIn posts to read as his own, so bin/linkedin-post
  # check and the blog spec refuse any draft that uses them. The voice guide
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
      'hype emoji' => /[\u{1F680}\u2728\u{1F525}\u{1F4A1}]/
    }.freeze

    def self.found(text)
      PATTERNS.filter_map do |name, re|
        "#{name}: #{text.scan(re).flatten.compact.first || text[re]}" if text.match?(re)
      end
    end
  end
end
