# frozen_string_literal: true

require 'yaml'

# A learning path on the engineering blog (/blog/paths/:slug): posts about one
# topic, each step building on the one before (Scott, 2026-12-26). A post is in
# one path at most (Scott, 2026-12-27; .shared_posts). Kept in
# content/blog/paths.yml. A path may list a post that isn't published yet: the
# page leaves it out, never naming it, and says more is on the way. A path
# shows once MINIMUM of its posts are published.
class BlogPath
  FILE = BlogPost::DIR.join('paths.yml')
  MINIMUM = 2

  # A teaser is one or two sentences (Scott, 2026-12-28), short enough for a card.
  TEASER = /\A[^.!?]+[.!?](?: [^.!?]+[.!?])?\z/
  TEASER_LENGTH = 200

  # Paths that were live and are gone => where their posts are now. Search
  # results and shared links still point at the old address, so it redirects.
  MOVED = { 'ship-safely' => 'run-a-team-of-ai-agents' }.freeze

  attr_reader :slug, :title, :icon, :teaser, :summary, :description, :posts

  def self.all = YAML.safe_load_file(FILE).map { |meta| new(meta) }

  # The paths a reader can follow, each holding its published posts
  # and any page of its own (BlogPage).
  def self.published(posts = BlogPost.entries, paths = all)
    paths.map { |path| path.with(posts) }.select { |path| path.posts.size >= MINIMUM }
  end

  def self.find_published!(slug)
    published.find { |path| path.slug == slug } || raise(ActiveRecord::RecordNotFound, "No blog path #{slug}")
  end

  # Listed, but without enough published posts to show yet.
  def self.waiting?(slug) = all.any? { |path| path.slug == slug } && published.none? { |path| path.slug == slug }

  # Posts that more than one path lists, which its spec refuses.
  def self.shared_posts(paths = all)
    paths.flat_map { |path| path.post_slugs.uniq }.tally.select { |_, count| count > 1 }.keys
  end

  def initialize(meta, posts = [])
    @meta = meta
    @slug, @title, @icon, @teaser, @summary, @description =
      meta.values_at('slug', 'title', 'icon', 'teaser', 'summary', 'description').map(&:to_s)
    @posts = posts
  end

  # This path holding those of the given posts it lists, in its own order.
  def with(posts) = self.class.new(@meta, post_slugs.filter_map { |slug| posts.find { |post| post.slug == slug } })

  def post_slugs = Array(@meta['posts'])
  def more_coming? = posts.size < post_slugs.size
  def minutes = posts.sum(&:minutes)
  def include?(post) = posts.any? { |item| item.slug == post.slug }

  # The post's number in the path, from 1.
  def part(post) = posts.index { |item| item.slug == post.slug } + 1

  # The post to read after this one, nil after the last.
  def after(post) = posts[part(post)]

  # What is wrong with the path, if anything (checked by its spec).
  def problems
    text_problems + post_problems
  end

  private

  def text_problems
    out = teaser_problems
    out.unshift('slug must be lowercase words joined by dashes') unless BlogPost::SLUG.match?(slug)
    out << 'icon is not in the icon font' unless MaterialSymbols.listed.include?(icon)
    missing = { title:, summary:, description: }.select { |_, text| text.blank? }
    out + missing.keys.map { |field| "#{field} is missing" }
  end

  def teaser_problems
    return [] if teaser.match?(TEASER) && teaser.length <= TEASER_LENGTH

    ["teaser must be one or two sentences, #{TEASER_LENGTH} characters at most"]
  end

  def post_problems
    listed = post_slugs.uniq
    out = listed == post_slugs ? [] : ['lists a post twice']
    out + (listed - (BlogPost.all + BlogPage.all).map(&:slug)).map { |post| "lists #{post}, which is not a post" }
  end
end
