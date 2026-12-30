# frozen_string_literal: true

require 'yaml'

# A post that follows Scott's story at /blog/career-change: one part of it told
# in full, with something the reader can use. Markdown in
# content/blog/career-change/<slug>.md. Essays, so the sections, tags and
# learning paths of a BlogPost don't apply.
#
# They go out one at a time (Scott, 2026-12-28), in the order of `position`.
# `published: true` and a `date` put one live. Until then it only shows in
# development, for review. "[Scott: ...]" marks a part only he can write:
# spec/models/career_change_post_spec.rb refuses a published post that has one.
class CareerChangePost
  GAP = /\[Scott: [^\]]*\]/

  attr_reader :slug, :title, :summary, :position, :date, :body

  def self.all
    return load_all unless Rails.env.production?

    @all ||= load_all
  end

  def self.load_all = CareerChangeEntry::DIR.glob('*.md').map { |file| from_file(file) }.sort_by(&:position)

  def self.from_file(file)
    meta, body = file.read(encoding: Encoding::UTF_8).match(BlogPost::FRONT_MATTER).captures
    new(YAML.safe_load(meta, permitted_classes: [Date]), body.strip)
  end

  # What a visitor can read.
  def self.listed = all.select { |post| post.published? || Rails.env.development? }

  def self.find(slug) = listed.find { |post| post.slug == slug }

  def initialize(meta, body)
    @slug, @title, @summary, @position, @date = meta.values_at('slug', 'title', 'summary', 'position', 'date')
    @published = meta['published'] == true
    @body = body
  end

  def published? = @published
  def view_key = "#{CareerChangeEntry::VIEW_KEY}/#{slug}"

  # The post after this one and the one before it, nil at either end.
  def following = self.class.listed.find { |post| post.position > position }
  def previous = self.class.listed.reverse.find { |post| post.position < position }

  # What stops it from going live, if anything.
  def problems
    body.scan(GAP).map { |gap| "Scott still has to write: #{gap}" } + (date ? [] : ['has no date']) + dead_links
  end

  # Reading time, rounded up.
  def minutes = (body.gsub(GAP, '').split.size / BlogPost::WORDS_PER_MINUTE.to_f).ceil

  private

  def dead_links
    live = (self.class.all.select(&:published?) + CareerChangeEntry.all).map(&:slug)
    (body.scan(%r{\]\(/blog/career-change/([a-z0-9-]+)\)}).flatten - live)
      .map { |slug| "links #{slug}, which is not published" }
  end
end
