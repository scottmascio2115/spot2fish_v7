# frozen_string_literal: true

require 'digest'

# The A to F grades of one blog post, for /admin (Scott, 2026-12-29). The
# questions are in content/blog/rubric.yml. Some are measured from the text
# (BlogGradeMeasures); the others were read and answered in
# content/blog/grades.yml, with the words from the post that earned each point.
# This class does the arithmetic, so the same answers always give the same grade.
#
# The answers belong to one version of a post. When its title, summary or text
# changes, `digest` no longer matches and the post shows as not graded until it
# is read again (rake blog:questions prints what to answer).
class BlogGrade
  RUBRIC = Rails.root.join('content/blog/rubric.yml')
  ANSWERS = Rails.root.join('content/blog/grades.yml')
  MOST_POINTS = 2
  LETTERS = { 'A' => 90, 'B' => 80, 'C' => 70, 'D' => 60 }.freeze
  # Scott's goal: at least a B in every category and an A on average.
  CATEGORY_GOAL = LETTERS.fetch('B')
  OVERALL_GOAL = LETTERS.fetch('A')

  Check = Data.define(:key, :question, :points, :fix, :measured)
  Category = Data.define(:key, :name, :checks) do
    def score = 100.0 * checks.sum(&:points) / (checks.size * MOST_POINTS)
    def letter = BlogGrade.letter(score)
    def on_target? = score >= CATEGORY_GOAL
    def to_improve = checks.select { |check| check.points < MOST_POINTS }
  end

  def self.rubric = YAML.safe_load_file(RUBRIC)
  def self.answers = YAML.safe_load_file(ANSWERS, permitted_classes: [Date]) || {}

  # Every post, drafts too, newest first. Kept in production, where the files
  # only change with a release.
  def self.for_all_posts
    return load_all unless Rails.env.production?

    @for_all_posts ||= load_all
  end

  def self.load_all
    rubric = self.rubric
    answers = self.answers
    BlogPost.all.map { |post| new(post, rubric:, answers: answers[post.slug]) }
  end
  private_class_method :load_all

  def self.letter(score) = LETTERS.find { |_, lowest| score >= lowest }&.first || 'F'

  def self.digest(post) = Digest::SHA256.hexdigest([post.title, post.summary, post.body].join("\n"))[0, 16]

  attr_reader :post

  def initialize(post, answers:, rubric: self.class.rubric)
    @post = post
    @rubric = rubric
    @answers = answers || {}
  end

  # The answers are about this text, and there is one for every question.
  def graded? = current? && unanswered.empty?

  def current? = @answers['digest'] == self.class.digest(post)

  def unanswered = read_checks.pluck('key') - checks_answered.keys

  def categories
    @categories ||= @rubric.map do |category|
      Category.new(key: category['key'], name: category['name'], checks: category['checks'].map { |c| check(c) })
    end
  end

  def score = categories.sum(&:score) / categories.size

  def letter = self.class.letter(score)

  def on_target? = score >= OVERALL_GOAL

  # The summary is the first thing a reader sees, so an A elsewhere can't make
  # up for a weak one (Scott, 2026-12-31).
  def strong_summary? = answer('summary')&.first == MOST_POINTS

  # What is wrong with the answers themselves: a point nobody can trace to the
  # post, or a lost one that doesn't say how to win it back.
  def problems
    return [] unless current?

    unanswered.map { |key| "#{key}: not answered" } +
      (checks_answered.keys - read_checks.pluck('key')).map { |key| "#{key}: not a question to answer" } +
      checks_answered.filter_map { |key, answer| answer_problem(key, answer) }
  end

  private

  def checks_answered = @answers['checks'] || {}

  def read_checks = @rubric.flat_map { |category| category['checks'] }.reject { |check| check['measured'] }

  def check(row)
    points, fix = row['measured'] ? measures.public_send(row['key']) : answer(row['key'])
    fix = nil if points == MOST_POINTS
    Check.new(key: row['key'], question: row['question'], points: points.to_i, fix:, measured: row['measured'] == true)
  end

  def answer(key) = checks_answered[key]&.values_at('points', 'fix')

  def measures = @measures ||= BlogGradeMeasures.new(post)

  def answer_problem(key, answer)
    points = answer['points']
    return "#{key}: points must be 0, 1 or 2" unless [0, 1, 2].include?(points)
    return "#{key}: needs a quote from the post" if points.positive? && !quoted?(key, answer['quote'])

    "#{key}: needs a fix" if points < MOST_POINTS && answer['fix'].blank?
  end

  def quoted?(key, quote)
    quote.present? && (key == 'summary' ? post.summary : post.body).squish.include?(quote.squish)
  end
end
