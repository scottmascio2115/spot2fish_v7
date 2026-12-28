# frozen_string_literal: true

# "Trader to Developer" at /blog/career-change: Scott's story (CareerChangeStory),
# and behind it his own pages from 2014, a week at a time (CareerChangeEntry). Read-only, cached and counted like the
# engineering blog it belongs to (BlogController).
class CareerChangeController < BasePublicController
  include CountsPageViews

  # A sendBeacon from a publicly cached page, for the reasons in BlogController.
  skip_forgery_protection only: :view

  def index
    @entries = CareerChangeEntry.all
    @view_total = BlogPageView.total(CareerChangeEntry::VIEW_KEY)
    cache_public 1.hour
  end

  def show
    @entry = CareerChangeEntry.find!(params[:slug])
    @view_total = BlogPageView.total(@entry.view_key)
    cache_public 1.hour
  end

  # POST /blog/career-change/views (the section) and /blog/career-change/:slug/views (a week).
  def view
    count_page_view(params[:slug] ? CareerChangeEntry.find!(params[:slug]).view_key : CareerChangeEntry::VIEW_KEY)
  end
end
