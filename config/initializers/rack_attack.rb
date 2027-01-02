# frozen_string_literal: true

# Network-level throttling for the AI endpoints. This stops rapid bursts before
# they ever reach AiController/Azure, complementing the per-user daily limits in
# AiController and the Azure-side budget/quota (see docs/azure_cost_controls.md).
class Rack::Attack # rubocop:disable Style/ClassAndModuleChildren -- reopens the gem's class
  AI_PATH_PREFIX = '/ai'

  # The client address every per-IP rule below counts against.
  #
  # Not `req.ip`: Rack reads the `Forwarded` header ahead of `X-Forwarded-For`,
  # and the platform router only rewrites the latter. A client that sent
  # `Forwarded: for=<anything>` would be counted under whatever address it
  # made up, a fresh one per request, and no per-IP limit would ever trip.
  # ActionDispatch::RemoteIp (earlier in the middleware stack) works from
  # REMOTE_ADDR and X-Forwarded-For only and skips trusted proxies, which is
  # the address the router vouches for. It is also what AiController's guest
  # cap and Turnstile use, so every limit agrees on who the client is.
  def self.client_ip(req)
    remote_ip = req.get_header('action_dispatch.remote_ip')
    (remote_ip ? remote_ip.to_s : req.get_header('REMOTE_ADDR').to_s).presence
  rescue ActionDispatch::RemoteIp::IpSpoofAttackError
    # Client-Ip and X-Forwarded-For disagree: count it against the peer that
    # connected to us rather than against either claimed address.
    req.get_header('REMOTE_ADDR').to_s.presence
  end

  def self.ai_request?(req)
    req.post? && req.path.start_with?(AI_PATH_PREFIX)
  end

  # The path as the router sees it: without a format suffix or trailing slash.
  # Rails routes `/users/sign_in.json` and `/users/sign_in/` to the same action
  # as `/users/sign_in`, so every exact-path rule below compares against this.
  # Otherwise a client could dodge a throttle by appending `.html`.
  def self.route_path(req)
    path = req.path.chomp('/').sub(/\.[A-Za-z0-9]+\z/, '').chomp('/')
    path.empty? ? '/' : path
  end

  # The account email a Devise form was submitted for, normalised so that case
  # and stray whitespace cannot be used to split one address across counters.
  def self.account_email(req)
    req.params.dig('user', 'email').to_s.downcase.strip.presence
  end

  # Feed public-spots searches with a typed location forward-geocode via
  # Nominatim (LocationGeocoder). The cache absorbs repeats; these throttles
  # are the backstop keeping us a good Nominatim citizen ('/' also serves
  # feed#index as the authenticated root).
  def self.geocode_search_request?(req)
    req.get? && ['/', '/feed'].include?(route_path(req)) &&
      req.params['type'] == 'public_spots' && req.params['q'].present?
  end

  def self.registration_request?(req) = req.post? && route_path(req) == '/users'

  def self.login_request?(req)
    req.post? && route_path(req) == '/users/sign_in'
  end

  # A view-count beacon: POST /blog/views, /blog/<slug>/views,
  # /blog/career-change/<week>/views or /agentic-flow/views.
  def self.blog_view_request?(req) = req.post? && route_path(req).match?(%r{\A/(blog(/[\w/-]+)?|agentic-flow)/views\z})

  # Asking for a password-reset email.
  def self.password_reset_request?(req)
    req.post? && route_path(req) == '/users/password'
  end

  # Asking for the confirmation email to be sent again.
  def self.confirmation_resend_request?(req)
    req.post? && route_path(req) == '/users/confirmation'
  end

  # The smoke suite's token-authenticated hooks (SmokeSignupsController). A run
  # makes three calls; the cap also bounds how fast anyone can guess at the
  # token. Per IP only: a global cap would let a stranger starve the real run.
  throttle('smoke_hooks/ip', limit: 20, period: 1.hour) do |req|
    client_ip(req) if route_path(req).start_with?('/smoke_test/')
  end

  # The readiness endpoint (ReadinessController) is public. Its answer is cached
  # in the process for a few seconds, so a flood cannot reach the database; this
  # keeps one address from holding web threads with it. The monitor asks once
  # every 15 minutes and the post-deploy gate once per deploy.
  throttle('readiness/ip', limit: 30, period: 1.minute) do |req|
    client_ip(req) if req.get? && route_path(req) == '/up/ready'
  end

  # View-count beacons (CountsPageViews: the blog and /agentic-flow). A reader
  # sends one per page load; each visitor counts once a day anyway, so this
  # only stops a flood from writing rows.
  throttle('blog_views/ip', limit: 30, period: 1.minute) { |req| client_ip(req) if blog_view_request?(req) }

  # The page behind a shared catch link (CatchSharesController), open to anyone.
  # The limit is loose because chat apps fetch link previews from a few shared
  # addresses. HEAD runs the action too, and Rails squeezes repeated slashes
  # before it routes, so //c/<token> is the same page.
  def self.catch_share_request?(req) = (req.get? || req.head?) && route_path(req).match?(%r{\A/+c/})

  throttle('catch_shares/ip', limit: 120, period: 1.minute) { |req| client_ip(req) if catch_share_request?(req) }

  # Per-IP burst limit on AI POSTs.
  throttle('ai/ip', limit: 15, period: 1.hour) do |req|
    client_ip(req) if ai_request?(req)
  end

  # Global safety net: cap total AI POSTs/minute across all clients so a
  # distributed flood can't run up the Azure bill faster than we can react.
  throttle('ai/global', limit: 60, period: 1.minute) do |req|
    'ai-global' if ai_request?(req)
  end

  # Per-IP burst limit on location searches (each cache miss is a Nominatim hit).
  throttle('geocode/ip', limit: 30, period: 5.minutes) do |req|
    client_ip(req) if geocode_search_request?(req)
  end

  # Global cap so many clients can't collectively hammer Nominatim.
  throttle('geocode/global', limit: 60, period: 1.minute) do |req|
    'geocode-global' if geocode_search_request?(req)
  end

  # Cap account creation per IP so a script can't mint accounts in bulk, even
  # if it gets past the signup Turnstile/honeypot.
  throttle('registrations/ip', limit: 5, period: 1.hour) do |req|
    client_ip(req) if registration_request?(req)
  end

  # Per-IP cap on login attempts: blunts automated password guessing from one
  # source before it ever reaches Devise/Warden.
  throttle('logins/ip', limit: 10, period: 20.minutes) do |req|
    client_ip(req) if login_request?(req)
  end

  # Per-email cap: stops slow, distributed credential stuffing against a single
  # account even when each attempt comes from a different IP.
  throttle('logins/email', limit: 5, period: 20.minutes) do |req|
    account_email(req) if login_request?(req)
  end

  # Reporting hides the reported item on the spot and, after a few items, stops
  # its author posting until an admin has looked (Reportable,
  # User#posting_suspended?). ReportsController caps each account per day; this
  # is the network-level backstop for one source driving many accounts.
  def self.report_request?(req)
    req.post? && route_path(req) == '/reports'
  end

  throttle('reports/ip', limit: 30, period: 1.hour) do |req|
    client_ip(req) if report_request?(req)
  end

  # The unsubscribe form needs no account and writes a row for an address it
  # has not seen before, so an unthrottled script could opt strangers out in
  # bulk or fill the prospects table.
  def self.unsubscribe_request?(req)
    req.post? && route_path(req) == '/email'
  end

  throttle('unsubscribes/ip', limit: 10, period: 20.minutes) do |req|
    client_ip(req) if unsubscribe_request?(req)
  end

  # Password-reset and confirmation-resend each send an email on demand, so
  # they get the same caps as login: per IP to stop one source mailing many
  # accounts (or probing which addresses exist), per email to stop one inbox
  # being flooded from many sources.
  throttle('password_resets/ip', limit: 10, period: 20.minutes) do |req|
    client_ip(req) if password_reset_request?(req)
  end

  throttle('password_resets/email', limit: 5, period: 20.minutes) do |req|
    account_email(req) if password_reset_request?(req)
  end

  throttle('confirmations/ip', limit: 10, period: 20.minutes) do |req|
    client_ip(req) if confirmation_resend_request?(req)
  end

  throttle('confirmations/email', limit: 5, period: 20.minutes) do |req|
    account_email(req) if confirmation_resend_request?(req)
  end

  # The trip page's Forecast frame (TripsController#forecast) can call the
  # National Weather Service for up to 5 spots. Counted per signed-in angler
  # (the Warden session key, so anglers sharing an address each get their
  # own), falling back to the address for a request without a session.
  # HEAD counts too: Rails answers it with the GET action, NWS calls included.
  def self.trip_forecast_request?(req) = (req.get? || req.head?) && route_path(req).match?(%r{\A/trips/\d+/forecast\z})

  throttle('trip_forecast/user', limit: 30, period: 10.minutes) do |req|
    next unless trip_forecast_request?(req)

    user_id = Array(req.session['warden.user.user.key']&.first).first
    user_id ? "user:#{user_id}" : "ip:#{client_ip(req)}"
  end

  throttle('trip_forecast/global', limit: 120, period: 1.minute) do |req|
    'trip-forecast-global' if trip_forecast_request?(req)
  end

  self.throttled_responder = lambda do |_req|
    [429, { 'Content-Type' => 'text/plain' },
     ["Whoa, easy there — Skipper needs a breather. Please try again shortly.\n"]]
  end

  # All dev traffic comes from one IP (localhost + the iOS simulator), so the
  # per-IP login/registration caps trip constantly during app testing.
  self.enabled = false if Rails.env.development?
end
