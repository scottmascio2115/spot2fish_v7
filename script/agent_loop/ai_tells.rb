# frozen_string_literal: true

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

    def self.found(text)
      PATTERNS.filter_map do |name, re|
        "#{name}: #{text.scan(re).flatten.compact.first || text[re]}" if text.match?(re)
      end
    end
  end
end
