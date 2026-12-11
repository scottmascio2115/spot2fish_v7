# frozen_string_literal: true

# Public, crawlable species pages: /fish (catalog) and /fish/:slug
# ("How to catch Largemouth Bass"). Each species page cross-links to the public
# spots where that fish has a public catch, so spots and species link both ways.
class FishController < BasePublicController
  SPOTS_LIMIT = 24

  def index
    cache_public 6.hours
    @fish_by_water = Fish.ordered.group_by(&:water_type)
  end

  def show
    @fish = Fish.find_by_slug!(params[:slug])
    @spots = spots_with_public_catch(@fish).load
    cache_listing(@fish.attributes, listed_rows_digest(@spots))
  end

  private

  # publicly_listed keeps private/flagged spots out; the Catch merge keeps
  # private or under-review catches from ever revealing a spot.
  def spots_with_public_catch(fish)
    Spot.publicly_listed
        .joins(:catches)
        .merge(Catch.shared_publicly.not_under_review)
        .where(catches: { fish_id: fish.id })
        .distinct.order(:name, :id).limit(SPOTS_LIMIT)
  end
end
