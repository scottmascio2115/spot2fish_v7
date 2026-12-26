# frozen_string_literal: true

require 'yaml'

# A post on the public engineering blog (/blog): a short "problem solved"
# write-up by Scott, kept as Markdown in content/blog/<date>-<slug>.md with its
# images in public/blog/<slug>/. Not a table: posts are reviewed in a pull
# request like code, and merging one publishes it.
#
# Every post uses the same four sections, in this order (Scott, 2026-12-19):
#   ## Problem
#   ## Solution
#   ## Product lesson learned
#   ## Technical lesson learned
# spec/models/blog_post_spec.rb fails on a post that is missing one, links an
# image that isn't in public/blog/<slug>/, or has incomplete front matter.
#
# /blog lists the most recent post first (Scott, 2026-12-21). Posts with the
# same date go by the `position` front matter, the later one in the series
# first (`position` is the post's number in the series, work/announcements/series.md).
# Readers can also sort it oldest first or by most views (.sorted), and narrow
# it by tag or by words in the title (.filtered). Every post has one or more
# `tags` from TAGS. BlogPath strings posts together into learning paths.
class BlogPost
  DIR = Rails.root.join('content/blog')
  SECTIONS = ['Problem', 'Solution', 'Product lesson learned', 'Technical lesson learned'].freeze
  FRONT_MATTER = /\A---\s*\n(.*?)\n---\s*\n(.*)\z/m
  SLUG = /\A[a-z0-9]+(?:-[a-z0-9]+)*\z/

  # Orders /blog offers (?sort=); anything else is DEFAULT_SORT.
  DEFAULT_SORT = 'newest'
  SORTS = [DEFAULT_SORT, 'oldest', 'views'].freeze

  # What a post can be tagged with, and the name readers see, in the order /blog
  # lists them. A tag no published post has yet isn't offered.
  TAGS = {
    'ai-agents' => 'AI agents',
    'tdd' => 'TDD',
    'testing' => 'Testing',
    'load-testing' => 'Load testing',
    'github-actions' => 'GitHub Actions',
    'releases' => 'Releases',
    'heroku' => 'Heroku',
    'azure' => 'Azure'
  }.freeze
  WORDS_PER_MINUTE = 200

  attr_reader :slug, :title, :date, :summary, :body, :cover, :cover_alt, :path, :position

  def self.all(dir = DIR)
    return load_all(dir) unless Rails.env.production?

    (@all ||= {})[dir.to_s] ||= load_all(dir)
  end

  def self.published(dir = DIR) = all(dir).select(&:published?)

  # `posts` in one of SORTS. `view_totals` is slug => views (BlogPageView.totals);
  # posts with equally many views go newest first.
  def self.sorted(posts, sort, view_totals = {})
    newest = posts.sort_by(&:newest_first)
    case sort
    when 'oldest' then newest.reverse
    when 'views' then newest.sort_by.with_index { |post, index| [-view_totals.fetch(post.slug, 0), index] }
    else newest
    end
  end

  # `posts` with the tag and every word of the query in their title.
  def self.filtered(posts, tag: nil, query: nil)
    words = searchable(query).split
    posts.select do |post|
      (tag.nil? || post.tags.include?(tag)) && words.all? { |word| searchable(post.title).include?(word) }
    end
  end

  def self.searchable(text) = text.to_s.downcase.tr('’', "'")

  def self.find_published!(slug, dir = DIR)
    published(dir).find { |post| post.slug == slug } ||
      raise(ActiveRecord::RecordNotFound, "No blog post #{slug}")
  end

  def self.load_all(dir)
    Pathname(dir).glob('*.md').map { |file| from_file(file) }.sort_by(&:newest_first)
  end

  def self.from_file(file)
    text = File.read(file, encoding: Encoding::UTF_8)
    match = text.match(FRONT_MATTER) or raise ArgumentError, "#{file}: no front matter"
    new(path: file.to_s, meta: YAML.safe_load(match[1], permitted_classes: [Date]) || {}, body: match[2].strip)
  end

  def initialize(path:, meta:, body:)
    @path = path
    @meta = meta
    @body = body
    @slug, @title, @summary, @cover_alt = meta.values_at('slug', 'title', 'summary', 'cover_alt').map(&:to_s)
    @date = Date.parse(meta['date'].to_s)
    @cover = meta['cover'].to_s.presence
    @published = meta['published'] == true
    @position = meta['position']&.to_i
  end

  def published? = @published

  def tags = Array(@meta['tags']).map(&:to_s)

  def newest_first = [-date.jd, -(position || 0), slug]

  # Reading time, rounded up.
  def minutes = (body.split.size / WORDS_PER_MINUTE.to_f).ceil

  # Section headings in the order they appear.
  def headings = body.scan(/^## (.+?)\s*$/).flatten

  # Image paths the post shows (body and cover), as served from public/.
  def image_paths
    paths = body.scan(%r{!\[[^\]]*\]\((/blog/[^)\s]+)\)}).flatten
    paths.unshift(cover) if cover
    paths.uniq
  end

  # What is wrong with the post, if anything (checked by its spec, not at render).
  def problems
    out = []
    out << 'slug must be lowercase words joined by dashes' unless SLUG.match?(slug)
    out << 'title is missing' if title.blank?
    out << 'summary is missing' if summary.blank?
    out << "sections must be exactly: #{SECTIONS.join(', ')}" unless headings == SECTIONS
    out + tag_problems + image_problems
  end

  private

  def tag_problems
    return ['has no tags: add one or more from BlogPost::TAGS'] if tags.empty?

    (tags - TAGS.keys).map { |tag| "tag #{tag} is not in BlogPost::TAGS" }
  end

  def image_problems
    image_paths.flat_map do |image|
      [("image #{image} is not under /blog/#{slug}/" unless image.start_with?("/blog/#{slug}/")),
       ("image #{image} is missing from public/" unless Rails.public_path.join(image.delete_prefix('/')).file?)]
    end.compact
  end
end
