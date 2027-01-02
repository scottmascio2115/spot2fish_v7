# frozen_string_literal: true

# "Trader to Developer" at /blog/career-change: Scott's story (CareerChangeStory),
# and behind it his own pages from 2014, a week at a time (CareerChangeEntry). Read-only, cached and counted like the
# engineering blog it belongs to (BlogController). A slug is one of those weeks
# or a post that follows the story (CareerChangePost).
class CareerChangeController < BasePublicController
  include CountsPageViews

  # A sendBeacon from a publicly cached page, for the reasons in BlogController.
  skip_forgery_protection only: :view

  def index
    @entries = CareerChangeEntry.all
    @posts = CareerChangePost.listed
    @view_total = BlogPageView.total(CareerChangeEntry::VIEW_KEY)
    cache_public 1.hour
  end

  def show
    @post = @entry = part(params[:slug])
    @view_total = BlogPageView.total(@entry.view_key)
    cache_public 1.hour
    render :post if @post.is_a?(CareerChangePost)
  end

  # POST /blog/career-change/views (the section) and /blog/career-change/:slug/views (a week).
  def view
    count_page_view(params[:slug] ? part(params[:slug]).view_key : CareerChangeEntry::VIEW_KEY)
  end

  private

  def part(slug) = CareerChangePost.find(slug) || CareerChangeEntry.find!(slug)
end
