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
# image that isn't in public/blog/<slug>/, or has incomplete front matter. A
# published post also can't name a file or command the repository doesn't have,
# or link a post that isn't published: if a post says we do it, we do it.
#
# /blog lists the most recent post first (Scott, 2026-12-21). Posts with the
# same date go by the `position` front matter, the later one in the series
# first (`position` is the post's number in the series, work/announcements/series.md).
# Readers can also sort it oldest first or by most views (.sorted).
class BlogPost
  DIR = Rails.root.join('content/blog')
  SECTIONS = ['Problem', 'Solution', 'Product lesson learned', 'Technical lesson learned'].freeze
  FRONT_MATTER = /\A---\s*\n(.*?)\n---\s*\n(.*)\z/m
  # A path in backticks, as in `bin/voice-check draft.md` (globs are left alone).
  NAMED_FILE = %r{`((?:app|bin|config|db|docs|e2e|lib|script|spec|work)/[\w./-]+)(?: [^`]*)?`}
  # Scott, 2026-12-26: a post teaches people, it doesn't only show off what was
  # done. From that day on it has numbered steps or a code example to try.
  TEACHES_SINCE = Date.new(2026, 12, 26)
  SOMETHING_TO_TRY = /^(?:1\. |```)/
  SLUG = /\A[a-z0-9]+(?:-[a-z0-9]+)*\z/

  # Orders /blog offers (?sort=); anything else is DEFAULT_SORT.
  DEFAULT_SORT = 'newest'
  SORTS = [DEFAULT_SORT, 'oldest', 'views'].freeze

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
    @body = body
    @slug, @title, @summary, @cover_alt = meta.values_at('slug', 'title', 'summary', 'cover_alt').map(&:to_s)
    @date = Date.parse(meta['date'].to_s)
    @cover = meta['cover'].to_s.presence
    @published = meta['published'] == true
    @position = meta['position']&.to_i
  end

  def published? = @published

  def newest_first = [-date.jd, -(position || 0), slug]

  # Section headings in the order they appear.
  def headings = body.scan(/^## (.+?)\s*$/).flatten

  # Image paths the post shows (body and cover), as served from public/.
  def image_paths
    paths = body.scan(%r{!\[[^\]]*\]\((/blog/[^)\s]+)\)}).flatten
    paths.unshift(cover) if cover
    paths.uniq
  end

  # What is wrong with the post, if anything (checked by its spec, not at render).
  def problems = text_problems + nothing_to_try + image_problems + (published? ? missing_files + dead_links : [])

  private

  def text_problems
    out = []
    out << 'slug must be lowercase words joined by dashes' unless SLUG.match?(slug)
    out << 'title is missing' if title.blank?
    out << 'summary is missing' if summary.blank?
    out << "sections must be exactly: #{SECTIONS.join(', ')}" unless headings == SECTIONS
    out
  end

  def nothing_to_try
    return [] if date < TEACHES_SINCE || body.match?(SOMETHING_TO_TRY)

    ['gives the reader nothing to try: add numbered steps or a code example']
  end

  def missing_files
    body.scan(NAMED_FILE).flatten.uniq.reject { |file| Rails.root.join(file).exist? }
        .map { |file| "names #{file}, which is not in the repository" }
  end

  def dead_links
    (body.scan(%r{\]\(/blog/([a-z0-9-]+)\)}).flatten.uniq - self.class.published(File.dirname(path)).map(&:slug))
      .map { |slug| "links /blog/#{slug}, which is not a published post" }
  end

  def image_problems
    image_paths.flat_map do |image|
      [("image #{image} is not under /blog/#{slug}/" unless image.start_with?("/blog/#{slug}/")),
       ("image #{image} is missing from public/" unless Rails.public_path.join(image.delete_prefix('/')).file?)]
    end.compact
  end
end
