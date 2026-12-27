# frozen_string_literal: true

require 'openssl'

# One visitor reading one blog page on one day (Scott, 2026-12-21: count views
# on each post and visitors to the /blog index). `page` is the post's slug, or
# INDEX for the list, or AGENTIC_FLOW for the /agentic-flow page (Scott,
# 2026-12-24). A reader is recognised by a keyed hash of the day, IP
# address and browser: works without an account or cookie, stores nothing
# personal, and the key changes the hash every day so readers can't be
# followed from one day to the next.
#
# Recorded by CountsPageViews from a beacon the page sends after it loads,
# so crawlers that don't run JavaScript are never counted and a page served from
# a shared cache still counts. Known bots and admins are skipped there too.
#
# The count of a post, and of /agentic-flow, shows on the page only from
# PUBLIC_THRESHOLD views (Scott: "once it reaches 100 views put it on index and show page"); /admin shows all.
class BlogPageView < ApplicationRecord
  INDEX = '_index' # can't clash with a post: slugs are [a-z0-9-] only
  AGENTIC_FLOW = '_agentic_flow'
  PUBLIC_THRESHOLD = 100

  # An estimate, not a count (Scott, 2026-12-27): visits to a page before its
  # views were counted. /agentic-flow went live on December 12 and has been
  # counted since December 24. Added to the totals, never stored as a view.
  BEFORE_COUNTING = { AGENTIC_FLOW => 20 }.freeze

  BOT_AGENT = /bot|crawl|spider|slurp|preview|fetch|scan|monitor|headless|lighthouse|
               curl|wget|python|ruby|java|go-http|axios|node|http/xi

  validates :page, :viewed_on, :visitor_digest, presence: true

  # Records the view: 1 when it counted, 0 when this visitor already did today.
  def self.record(page:, ip:, user_agent:, on: Time.zone.today)
    result = insert_all(
      [{ page:, viewed_on: on, visitor_digest: visitor_digest(on, ip, user_agent), created_at: Time.current }],
      unique_by: :index_blog_page_views_once_a_day
    )
    result.rows.size
  end

  def self.visitor_digest(day, ip, user_agent)
    key = Rails.application.key_generator.generate_key('blog-page-view-visitor', 32)
    OpenSSL::HMAC.hexdigest('SHA256', key, [day.iso8601, ip, user_agent].join('|'))
  end

  def self.bot?(user_agent) = user_agent.blank? || BOT_AGENT.match?(user_agent)

  # page => all-time views, with BEFORE_COUNTING. One query.
  def self.totals = group(:page).count.merge(BEFORE_COUNTING) { |_, counted, before| counted + before }

  # The same for one page.
  def self.total(page) = where(page:).count + BEFORE_COUNTING.fetch(page, 0)

  # The count to print on the page itself, or nil below the threshold.
  def self.public_count(total)
    total.to_i >= PUBLIC_THRESHOLD ? total.to_i : nil
  end
end
