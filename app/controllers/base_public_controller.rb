# frozen_string_literal: true

# Shared base for anonymous, crawlable SEO pages (spots, species, marketing).
# Centralizes the public posture: no auth/EULA, the marketing "public" layout,
# real 404s for missing records (not the app's default redirect-to-login), and
# HTTP caching helpers so these identical-per-URL pages are CDN/proxy cacheable.
class BasePublicController < ApplicationController
  skip_before_action :authenticate_user!
  skip_before_action :ensure_eula!
  layout 'public'

  # Override ApplicationController#record_not_found (which redirects to the
  # auth-gated spots_path): anonymous visitors get a branded, crawlable 404 —
  # and a genuine 404 status, so Google drops dead URLs instead of treating a
  # soft redirect as a live page.
  rescue_from ActiveRecord::RecordNotFound, with: :render_public_not_found

  private

  def render_public_not_found
    render 'errors/not_found', status: :not_found, layout: 'public'
  end

  # Cache-Control: public for pages that don't vary per visitor. Callers pass a
  # duration; a CDN or the browser can then serve the page without hitting Rails.
  # Skipped in test: Capybara reuses one Chrome session across the suite, so a
  # cacheable response (e.g. the map_data JSON) fetched in one example would be
  # served from the browser's HTTP cache in later examples with different DBs.
  def cache_public(duration)
    return if Rails.env.test?

    expires_in duration, public: true
  end
end
