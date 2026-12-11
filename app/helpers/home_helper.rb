# frozen_string_literal: true

module HomeHelper
  # The landing page prints its headline counts in several places and is
  # rendered by more than one controller (HomeController#index, and a failed
  # sign-up re-rendering it), so the counts are read here, once per render.
  def landing_stats
    @landing_stats ||= LandingStats.fetch
  end
end
