# frozen_string_literal: true

require 'yaml'

# One week behind "Trader to Developer" (/blog/career-change): the pages Scott wrote in
# 2014 as an apprentice developer, after leaving trading. They sit on the
# engineering blog in a section of their own, apart from its posts (Scott,
# 2026-12-28: keep the pages the same, separate from the AI posts).
#
# The words are his from 2014 and stay as they are, typos included:
# spec/models/career_change_entry_spec.rb holds a fingerprint of each week and
# fails when one changes. Kept as HTML in content/blog/career-change/<slug>.html,
# taken from his My_Apprenticeship_Patterns repository. `quote`, which titles
# the week, is a line from its own text. Not a BlogPost: none of the rules for
# new posts (sections, tags, voice, learning paths) apply.
class CareerChangeEntry
  DIR = BlogPost::DIR.join('career-change')
  VIEW_KEY = 'career-change' # what BlogPageView counts the section's own page under

  # A principle from the book Apprenticeship Patterns, and where the week uses it.
  Pattern = Data.define(:name, :anchor)

  attr_reader :slug, :label, :from, :to, :quote, :heading, :patterns, :body

  # Every week, in the order they were written.
  def self.all
    return load_all unless Rails.env.production?

    @all ||= load_all
  end

  def self.load_all = DIR.glob('week*.html').map { |file| from_file(file) }.sort_by(&:from)

  def self.from_file(file)
    meta, body = file.read(encoding: Encoding::UTF_8).match(BlogPost::FRONT_MATTER).captures
    new(YAML.safe_load(meta, permitted_classes: [Date]), body.strip)
  end

  def self.find!(slug)
    all.find { |entry| entry.slug == slug } || raise(ActiveRecord::RecordNotFound, "No career change week #{slug}")
  end

  # How Scott introduced the pages in 2014.
  def self.welcome = DIR.join('welcome.html').read(encoding: Encoding::UTF_8)

  def initialize(meta, body)
    @slug, @label, @from, @to, @quote, @heading = meta.values_at('slug', 'label', 'from', 'to', 'quote', 'heading')
    @patterns = Array(meta['patterns']).map { |pattern| Pattern.new(**pattern.symbolize_keys) }
    @body = body
  end

  def title = "#{label}: “#{quote}”"
  def view_key = "#{VIEW_KEY}/#{slug}"

  # Reading time, rounded up.
  def minutes = (text.split.size / BlogPost::WORDS_PER_MINUTE.to_f).ceil

  def text = Nokogiri::HTML5.fragment(body).text

  # The week before and after this one, nil at either end.
  def previous = self.class.all.reverse.find { |entry| entry.from < from }
  def following = self.class.all.find { |entry| entry.from > from }
end
