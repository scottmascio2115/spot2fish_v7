# frozen_string_literal: true

# Be sure to restart your server when you modify this file.

# Content Security Policy — REPORT-ONLY.
#
# The header sent is `Content-Security-Policy-Report-Only`: browsers log
# violations to the devtools console but block nothing. It exists so the policy
# can be tuned against real traffic before anyone flips it to enforcing.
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
# 'unsafe-inline' is still required — a nonce strategy is the follow-up:
#   script-src   layouts/_theme_script (pre-paint dark theme), the GA config
#                snippet in layouts/_analytics, the Shepherd tour script in
#                application/_abraham, and Chartkick's per-chart <script> on
#                the admin pages.
#   style-src    `style=` attributes in views and helpers (avatar_tag sizing,
#                admin funnel bars, a few form controls), plus styles injected
#                at runtime by Google Maps.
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
    google_maps = %w[https://*.googleapis.com https://*.gstatic.com]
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
                       'https://player.vimeo.com', turnstile
    policy.connect_src :self, *google_maps, *google_analytics, plausible
    policy.worker_src  :self, :blob
  end

  # Report violations without enforcing the policy.
  config.content_security_policy_report_only = true
end
