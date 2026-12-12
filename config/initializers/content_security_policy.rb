# frozen_string_literal: true

# Be sure to restart your server when you modify this file.

# Content Security Policy: ENFORCED.
#
# Browsers block what the policy does not allow. What that buys today: no
# script, frame, font or stylesheet from a host that is not listed, no plugin
# content, no <base> hijack, no form posting to another site, no framing by
# another site, and fetch/XHR/WebSocket only to the listed hosts.
#
# The switch back, without a code change: set CSP_REPORT_ONLY=1 and restart.
# The same policy is then sent as `Content-Security-Policy-Report-Only`
# (browsers log, block nothing). The post-deploy gate and the monitor accept
# either header and say which one they saw.
#
# Every JS system example fails when the browser blocks something under the
# policy (spec/support/csp_violations.rb), so a new inline script, host or
# embed is caught by the suite.
#
# The policy is built from what the layouts, views and bundles actually load
# (web layouts and the Hotwire Native `:app` variant share it):
#
#   script-src   Google Maps JS (spots pages + public-spots search), Cloudflare
#                Turnstile, and whichever analytics tag is configured (GA4 via
#                googletagmanager.com, or Plausible).
#   style-src    Same-origin only for the app's own pages: the fonts (Roboto,
#   font-src     Material Symbols) are self-hosted under /assets. The Google
#                Fonts hosts stay listed for ONE reason: the Google Maps script
#                (spots pages, public-spots search) injects its own Roboto
#                stylesheet from fonts.googleapis.com / fonts.gstatic.com at
#                runtime. No layout or stylesheet of the app references them.
#   img-src      Any https image. Link-preview cards render the unfurled page's
#                og:image from whatever host the linked site uses, so this cannot
#                be an allowlist. It also covers YouTube thumbnails (i.ytimg.com),
#                OSM tiles for Leaflet (tile.openstreetmap.org), Google Maps
#                tiles, and Active Storage's signed redirects to Azure Blob
#                Storage (*.blob.core.windows.net). `data:` is for Leaflet /
#                Google Maps sprites, `blob:` for upload previews
#                (file_preview_controller.js).
#   frame-src    Video embeds (youtube.com on the landing page,
#                youtube-nocookie.com and player.vimeo.com in posts) and the
#                Turnstile challenge iframe.
#   connect-src  Same-origin fetch/XHR and the Action Cable socket, plus Google
#                Maps/Places and the analytics beacons.
#   worker-src   Google Maps spins up blob: workers.
#
# 'unsafe-inline' is still required, so the policy does not yet stop an
# injected inline script. Removing it from script-src needs, in this order:
#   1. a nonce on layouts/_theme_script, the GA snippet in layouts/_analytics,
#      the Shepherd tour script in application/_abraham and Chartkick's
#      per-chart <script> on the admin pages;
#   2. a nonce that survives Turbo Drive visits and the public pages' fragment
#      and HTTP caches (a per-request nonce inside a cached fragment is stale).
# style-src needs it for `style=` attributes in views and helpers (avatar_tag
# sizing, admin funnel bars, a few form controls) and for the styles Google
# Maps injects at runtime; that one is expected to stay.
#
# No report-uri/report-to is set: the app has no CSP report collector. Sentry
# can collect them — add `policy.report_uri` with the project's "Security
# Headers" CSP endpoint (Sentry → Project Settings → Security Headers), which is
# derived from the same project as SENTRY_DSN.
#
# Sources are static on purpose. A proc source needs a controller to evaluate
# against, and responses that do not come from one (Rack apps, engines) would
# raise.
Rails.application.configure do
  config.content_security_policy do |policy|
    # The hosts Google documents for the Maps JavaScript API under a CSP.
    google_maps = %w[https://*.googleapis.com https://*.gstatic.com https://*.google.com]
    google_analytics = %w[https://www.googletagmanager.com https://*.google-analytics.com
                          https://*.analytics.google.com]
    turnstile = 'https://challenges.cloudflare.com'
    plausible = 'https://plausible.io'

    policy.default_src     :self
    policy.base_uri        :self
    policy.object_src      :none
    policy.form_action     :self
    policy.frame_ancestors :self
    policy.manifest_src    :self
    policy.media_src       :self

    policy.script_src  :self, :unsafe_inline, *google_maps, turnstile,
                       'https://www.googletagmanager.com', plausible
    # Google Fonts hosts: only for the stylesheet Google Maps injects (see above).
    policy.style_src   :self, :unsafe_inline, 'https://fonts.googleapis.com'
    policy.font_src    :self, 'https://fonts.gstatic.com'
    policy.img_src     :self, :data, :blob, :https
    policy.frame_src   :self, 'https://www.youtube.com', 'https://www.youtube-nocookie.com',
                       'https://player.vimeo.com', 'https://*.google.com', turnstile
    policy.connect_src :self, :data, :blob, *google_maps, *google_analytics, plausible
    policy.worker_src  :self, :blob
  end

  # Enforced unless the switch above is set.
  config.content_security_policy_report_only = ENV['CSP_REPORT_ONLY'].present?
end
