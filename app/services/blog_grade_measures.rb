# frozen_string_literal: true

require Rails.root.join('script/agent_loop/voice')

# The blog grade checks a script can answer from the text alone (`measured` in
# content/blog/rubric.yml). Each returns [points, fix]: 2 points for yes, 1 for
# partly, 0 for no, and what to change when it isn't a 2.
class BlogGradeMeasures
  CODE = /^```.*?^```/m
  STEPS = /^1\. /
  IMAGE = /!\[[^\]]*\]\([^)]*\)/

  def self.voice = @voice ||= AgentLoop::Voice.new

  def initialize(post)
    @post = post
  end

  def try_it
    has = { 'a code example to copy' => @post.body.match?(CODE),
            'numbered steps to follow' => @post.body.match?(STEPS) }
    missing = has.reject { |_, there| there }.keys
    [2 - missing.size, "Add #{missing.join(' and ')}."]
  end

  def voice
    off = self.class.voice.problems(@post.body) + AgentLoop::AiTells.found(prose, titles: BlogPost.all.map(&:title))
    off += [long_paragraphs].compact
    [[2 - off.size, 0].max, "Rewrite what bin/voice-check names: #{off.join('; ')}."]
  end

  # Flesch reading ease: 60 to 70 is plain English, and lower is harder.
  def plain
    ease = 206.835 - (1.015 * words.size / sentences) - (84.6 * words.sum { |word| syllables(word) } / words.size)
    [at_least(ease, 60, 50), "Shorter words and sentences: its reading ease is #{ease.round}, and 60 is plain English."]
  end

  def finished
    problems = @post.problems
    [problems.empty? ? 2 : 0, "Fix: #{problems.join('; ')}."]
  end

  def numbers
    share = AgentLoop::Voice.measure(prose)[:values].fetch(:numbers)
    [at_least(share, 1.5, 0.75), "Name more counts and how long things took: it has #{share.round(1)} per 100 words."]
  end

  def length = [at_most(@post.minutes, 8, 10), "Cut it to 8 minutes or less. It takes #{@post.minutes}."]

  def paragraphs
    # Each step of a list is a paragraph of its own.
    longest = prose.split(/\n\s*\n|\n(?=\d+\. |[-*] )/).map { |paragraph| paragraph.split.size }.max.to_i
    [at_most(longest, 100, 140), "Split the longest paragraph: it has #{longest} words."]
  end

  def title
    size = @post.title.size
    [at_most(size, 70, 90), "Shorten the title: it has #{size} characters."]
  end

  def pictures
    count = @post.body.scan(IMAGE).size
    [[count, 2].min, "Add a picture: it shows #{count}."]
  end

  def code_width
    widest = @post.body.scan(CODE).flat_map(&:lines).map { |line| line.chomp.size }.max.to_i
    [at_most(widest, 48, 70), "Break the code lines so they fit a phone: the widest has #{widest} characters."]
  end

  private

  # Short paragraphs are part of the tone Scott chose for posts from 2027 on.
  def long_paragraphs
    AgentLoop::Voice.long_paragraphs(@post.body) if @post.date.to_s >= AgentLoop::Voice::TONE_FROM
  end

  def at_most(value, yes, partly) = at_least(-value, -yes, -partly)

  def at_least(value, yes, partly)
    return 2 if value >= yes

    value >= partly ? 1 : 0
  end

  def prose = @prose ||= AgentLoop::Voice.prose(@post.body)

  def words = @words ||= prose.scan(/[A-Za-z][A-Za-z']*/)

  def sentences = [prose.split(/(?<=[.!?:])["')]*\s+/).count { |sentence| sentence.match?(/\w/) }, 1].max

  # Vowel groups, less a silent e: close enough over a whole post.
  def syllables(word)
    plain = word.downcase.delete("'").sub(/(?<=[^aeiouyl])e\z/, '')
    [plain.scan(/[aeiouy]+/).size, 1].max
  end
end
