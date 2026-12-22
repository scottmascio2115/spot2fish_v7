# frozen_string_literal: true

# Shared base for anonymous, crawlable SEO pages (spots, species, marketing).
# Centralizes the public posture: no auth/EULA, the marketing "public" layout,
# real 404s for missing records (not the app's default redirect-to-login), and
# HTTP caching helpers so these identical-per-URL pages are CDN/proxy cacheable.
class BasePublicController < ApplicationController
  skip_before_action :authenticate_user!
  skip_before_action :ensure_eula!
  layout 'public'

  # How long a browser or shared cache may show a spot-bearing page without
  # asking again — which is also the longest a delisted spot can stay visible
  # in a copy somebody already holds. See cache_listing.
  LISTING_MAX_AGE = 5.minutes

  # On unless the environment switches it off. Only config/environments/test.rb
  # does: Capybara reuses one Chrome session across the suite, so a cacheable
  # response (e.g. the map_data JSON) fetched in one example would be served
  # from the browser's HTTP cache in later examples with different DBs.
  # Request specs that cover the caching switch it on for themselves.
  class_attribute :http_caching_enabled, default: Rails.configuration.x.public_http_caching != false

  # Part of every ETag this controller family sends: the three things the shared
  # layout varies on besides the action's own data.
  etag { [user_signed_in?, privacy_signal?, public_layout_version] if http_caching_enabled }

  # Override ApplicationController#record_not_found (which redirects to the
  # auth-gated spots_path): anonymous visitors get a branded, crawlable 404 —
  # and a genuine 404 status, so Google drops dead URLs instead of treating a
  # soft redirect as a live page.
  rescue_from ActiveRecord::RecordNotFound, with: :render_public_not_found

  helper_method :winter_species_content?

  private

  # Species pages' winter section (S2F-086). Anonymous visitors see it only at
  # `on`: the admins and pct:25 stages reach signed-in members only.
  def winter_species_content?
    FeatureFlag.enabled?(:winter_species_content, current_user)
  end

  def render_public_not_found
    render 'errors/not_found', status: :not_found, layout: 'public'
  end

  # Cache-Control: public for pages that don't vary per visitor AND list no
  # spots (FAQ, solunar outlook, species catalog). Callers pass a duration; a
  # CDN or the browser can then serve the page without hitting Rails. Anything
  # that prints a spot must use cache_listing instead — a long max-age keeps a
  # delisted spot on screen for as long as the cached copy lives.
  def cache_public(duration)
    return unless http_caching_enabled

    vary_on_privacy_signal
    expires_in duration, public: true
  end

  # HTTP caching for pages that print rows derived from Spot.publicly_listed.
  # Call it once the action has loaded what it renders:
  #
  #   cache_listing(listed_rows_digest(@spots))
  #
  # `rendered` is everything the page prints that can change between requests;
  # its digest becomes the ETag, so a spot leaving the listing (made private,
  # deleted, reported, owner flagged as smoke) changes the validator and the
  # next revalidation gets a fresh 200. A request whose validator still matches
  # is answered 304 here and the action's render is skipped (check performed?
  # before an explicit render). Never pass exact coordinates or other private
  # fields: an ETag is public, pass only what the page itself shows.
  #
  # Freshness is LISTING_MAX_AGE with must-revalidate and deliberately no
  # stale-while-revalidate / stale-if-error: either would let a cache keep
  # serving a delisted spot past the window.
  def cache_listing(*rendered, template: nil)
    # A flash is one-visitor, one-time content: leave Rails' default
    # (private, revalidate every time) in place.
    return if !http_caching_enabled || flash.any?

    vary_on_privacy_signal
    shareable = !user_signed_in?
    expires_in LISTING_MAX_AGE, public: shareable, must_revalidate: true
    options = { etag: Digest::SHA256.hexdigest(rendered.to_json), public: shareable }
    options[:template] = template unless template.nil?
    fresh_when(**options)
  end

  # The layout leaves analytics out for a browser that sends a privacy signal,
  # so a stored copy only serves requests that agree on it. Vary keeps the
  # copies apart; the ETag above stops a 304 from keeping the wrong one.
  # Appends: Rails adds its own names when it renders.
  def vary_on_privacy_signal
    response.headers['Vary'] = [response.headers['Vary'].presence, *PrivacySignal::HEADERS].compact.join(', ')
  end

  # Digest of the rows a spot list prints through public_spots/_spot_link (and
  # the directory's state grouping), in the order given: which spots, plus every
  # field a row shows. Built from records the action already loaded, so it
  # costs no query. updated_at is included for edits to anything else, but the
  # printed fields are listed too because backfills written with update_column
  # skip it.
  def listed_rows_digest(spots)
    rows = spots.map do |spot|
      [spot.id, spot.slug, spot.name, spot.state, spot.location_label, spot.updated_at&.utc&.iso8601(6)]
    end
    Digest::SHA256.hexdigest(rows.to_json)
  end

  # Digested asset paths change on any deploy that changes the bundles, and the
  # layout digest on any change to the layout or its partials. Without them a
  # 304 would keep a browser on HTML that points at assets from an old release.
  def public_layout_version
    [
      helpers.asset_path('application.css'),
      helpers.asset_path('application.js'),
      ActionView::Digestor.digest(name: 'layouts/public', format: :html, finder: lookup_context)
    ]
  end
end
