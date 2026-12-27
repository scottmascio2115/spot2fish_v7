# frozen_string_literal: true

require 'yaml'

# A page with an address of its own, such as /agentic-flow, that /blog lists
# next to its posts and a learning path can have as a step (Scott, 2026-12-27:
# keep the page how it is, but include it). Kept in content/blog/pages.yml.
#
# It answers what a list entry or a path step is asked, like a BlogPost, but it
# isn't one: BlogPost.published doesn't have it, so it gets no /blog/:slug
# address, no second sitemap line and none of the checks on a post's text.
class BlogPage < BlogPost
  FILE = DIR.join('pages.yml')
  LOCAL_PATH = %r{\A/[a-z0-9][a-z0-9/-]*\z}

  def self.all
    YAML.safe_load_file(FILE, permitted_classes: [Date]).map { |meta| new(meta) }
  end

  def initialize(meta)
    super(path: FILE.to_s, meta:, body: '')
  end

  def href = @meta['href'].to_s
  def view_key = @meta['view_key'].to_s
  def minutes = @meta['minutes']

  # What is wrong with the entry, if anything (checked by its spec).
  def problems = missing_text + address_problems + tag_problems

  private

  def missing_text
    { title:, summary:, view_key: }.select { |_, text| text.blank? }.keys.map { |field| "#{field} is missing" }
  end

  def address_problems
    out = []
    out << 'slug must be lowercase words joined by dashes' unless SLUG.match?(slug)
    out << 'minutes must be a whole number above 0' unless minutes.is_a?(Integer) && minutes.positive?
    out << 'href must be a page of this site, like /agentic-flow' unless LOCAL_PATH.match?(href)
    out
  end
end
