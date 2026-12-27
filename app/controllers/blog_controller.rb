# frozen_string_literal: true

# Public engineering blog at /blog: Scott's short "problem solved" posts about
# building Spot2Fish (BlogPost, content/blog/). Read-only and identical for
# every visitor, so it is cached like the other public pages.
#
# Views are counted by BlogPageView from a beacon the page sends after it loads
# (`view`), not here: a cached page never reaches these actions, and crawlers
# that don't run JavaScript never send it. A post's count prints under its
# title from BlogPageView::PUBLIC_THRESHOLD views, so the cached page can lag
# the true count by up to the cache time.
class BlogController < BasePublicController
  include CountsPageViews

  # The beacon (navigator.sendBeacon) can't carry a CSRF token, and the page it
  # comes from is publicly cached, so any token in it would be someone else's.
  # The action only adds a deduplicated count, rate-limited in rack_attack.rb.
  skip_forgery_protection only: :view

  def index
    cache_public 1.hour
    load_filter
    published = BlogPost.published
    @view_totals = BlogPageView.totals
    @latest = published.min_by(&:newest_first)
    @tag_counts = published.flat_map(&:tags).tally
    @paths = BlogPath.published(published)
    @posts = BlogPost.sorted(BlogPost.filtered(published, tag: @tag, query: @query), @sort, @view_totals)
  end

  def show
    @post = BlogPost.find_published!(params[:slug])
    mine, others = BlogPath.published.partition { |path| path.include?(@post) }
    @path = mine.first
    @next_path = others.first
    @view_total = BlogPageView.where(page: @post.slug).count
    cache_public 1.hour
  end

  # GET /blog/paths/:slug, a learning path. One that is waiting for its posts
  # sends the reader to /blog for now; one that is gone, to its successor.
  def path
    slug = params[:slug]
    successor = BlogPath::MOVED[slug]
    return redirect_to(blog_learning_path_path(successor), status: :moved_permanently) if successor
    return redirect_to(blog_path(anchor: 'paths')) if BlogPath.waiting?(slug)

    @path = BlogPath.find_published!(slug)
    cache_public 1.hour
  end

  # POST /blog/views (the index) and /blog/:slug/views (a post).
  def view
    count_page_view(params[:slug] ? BlogPost.find_published!(params[:slug]).slug : BlogPageView::INDEX)
  end

  private

  # What the reader asked /blog for. Anything unknown or malformed is ignored.
  def load_filter
    sort, tag, query = params.values_at(:sort, :tag, :q)
    @sort = BlogPost::SORTS.include?(sort) ? sort : BlogPost::DEFAULT_SORT
    @tag = tag if BlogPost::TAGS.key?(tag)
    @query = query.strip.first(100).presence if query.is_a?(String)
  end
end
