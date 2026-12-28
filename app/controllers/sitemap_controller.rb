# frozen_string_literal: true

class SitemapController < ApplicationController
  skip_before_action :authenticate_user!
  skip_before_action :ensure_eula!

  def index
    # publicly_listed guarantees only crawlable public spots; slug guards against
    # linking spots that haven't been slugged yet. select avoids N+1.
    @spots = Spot.publicly_listed.where.not(slug: [nil, ''])
                 .select(:slug, :updated_at, :state, :city).to_a
    @states = @spots.filter_map { |spot| spot.state.presence }.uniq
    @cities = geo_pairs(@spots)
    @fish = Fish.ordered.to_a
    @blog_posts = BlogPost.published
    @blog_paths = BlogPath.published
    @career_change_entries = CareerChangeEntry.all

    respond_to(&:xml)
  end

  private

  def geo_pairs(spots)
    spots.filter_map { |spot| [spot.state, spot.city] if spot.state.present? && spot.city.present? }.uniq
  end
end
