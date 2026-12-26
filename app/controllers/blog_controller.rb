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
    @sort = BlogPost::SORTS.include?(params[:sort]) ? params[:sort] : BlogPost::DEFAULT_SORT
    @view_totals = BlogPageView.totals
    @posts = BlogPost.sorted(BlogPost.published, @sort, @view_totals)
  end

  def show
    @post = BlogPost.find_published!(params[:slug])
    @view_total = BlogPageView.where(page: @post.slug).count
    cache_public 1.hour
  end

  # POST /blog/views (the index) and /blog/:slug/views (a post).
  def view
    count_page_view(params[:slug] ? BlogPost.find_published!(params[:slug]).slug : BlogPageView::INDEX)
  end
end
