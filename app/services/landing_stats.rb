# frozen_string_literal: true

# Headline numbers on the anonymous landing page ("Trusted by N anglers",
# "N spots saved", "Explore N public fishing spots"). They are social proof,
# not live data, so one set of counts is shared by every visitor for a few
# minutes instead of three COUNTs running on each hit. Only totals are cached;
# the public-spot total still comes from Spot.publicly_listed.
class LandingStats
  CACHE_KEY = 'landing-stats/v1'
  TTL = 5.minutes

  Counts = Struct.new(:anglers, :spots, :public_spots, keyword_init: true)

  def self.fetch
    Counts.new(**Rails.cache.fetch(CACHE_KEY, expires_in: TTL) { count })
  end

  def self.count
    { anglers: User.count, spots: Spot.count, public_spots: Spot.publicly_listed.count }
  end
  private_class_method :count
end
