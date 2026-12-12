# frozen_string_literal: true

# Network-level throttling for the AI endpoints. This stops rapid bursts before
# they ever reach AiController/Azure, complementing the per-user daily limits in
# AiController and the Azure-side budget/quota (see docs/azure_cost_controls.md).
class Rack::Attack # rubocop:disable Style/ClassAndModuleChildren -- reopens the gem's class
  AI_PATH_PREFIX = '/ai'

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

  def self.registration_request?(req)
    req.post? && route_path(req) == '/users'
  end

  def self.login_request?(req)
    req.post? && route_path(req) == '/users/sign_in'
  end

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
    req.ip if route_path(req).start_with?('/smoke_test/')
  end

  # The readiness endpoint (ReadinessController) is public. Its answer is cached
  # in the process for a few seconds, so a flood cannot reach the database; this
  # keeps one address from holding web threads with it. The monitor asks once
  # every 15 minutes and the post-deploy gate once per deploy.
  throttle('readiness/ip', limit: 30, period: 1.minute) do |req|
    req.ip if req.get? && route_path(req) == '/up/ready'
  end

  # Per-IP burst limit on AI POSTs.
  throttle('ai/ip', limit: 15, period: 1.hour) do |req|
    req.ip if ai_request?(req)
  end

  # Global safety net: cap total AI POSTs/minute across all clients so a
  # distributed flood can't run up the Azure bill faster than we can react.
  throttle('ai/global', limit: 60, period: 1.minute) do |req|
    'ai-global' if ai_request?(req)
  end

  # Per-IP burst limit on location searches (each cache miss is a Nominatim hit).
  throttle('geocode/ip', limit: 30, period: 5.minutes) do |req|
    req.ip if geocode_search_request?(req)
  end

  # Global cap so many clients can't collectively hammer Nominatim.
  throttle('geocode/global', limit: 60, period: 1.minute) do |req|
    'geocode-global' if geocode_search_request?(req)
  end

  # Cap account creation per IP so a script can't mint accounts in bulk, even
  # if it gets past the signup Turnstile/honeypot.
  throttle('registrations/ip', limit: 5, period: 1.hour) do |req|
    req.ip if registration_request?(req)
  end

  # Per-IP cap on login attempts: blunts automated password guessing from one
  # source before it ever reaches Devise/Warden.
  throttle('logins/ip', limit: 10, period: 20.minutes) do |req|
    req.ip if login_request?(req)
  end

  # Per-email cap: stops slow, distributed credential stuffing against a single
  # account even when each attempt comes from a different IP.
  throttle('logins/email', limit: 5, period: 20.minutes) do |req|
    account_email(req) if login_request?(req)
  end

  # Password-reset and confirmation-resend each send an email on demand, so
  # they get the same caps as login: per IP to stop one source mailing many
  # accounts (or probing which addresses exist), per email to stop one inbox
  # being flooded from many sources.
  throttle('password_resets/ip', limit: 10, period: 20.minutes) do |req|
    req.ip if password_reset_request?(req)
  end

  throttle('password_resets/email', limit: 5, period: 20.minutes) do |req|
    account_email(req) if password_reset_request?(req)
  end

  throttle('confirmations/ip', limit: 10, period: 20.minutes) do |req|
    req.ip if confirmation_resend_request?(req)
  end

  throttle('confirmations/email', limit: 5, period: 20.minutes) do |req|
    account_email(req) if confirmation_resend_request?(req)
  end

  self.throttled_responder = lambda do |_req|
    [429, { 'Content-Type' => 'text/plain' },
     ["Whoa, easy there — Skipper needs a breather. Please try again shortly.\n"]]
  end

  # All dev traffic comes from one IP (localhost + the iOS simulator), so the
  # per-IP login/registration caps trip constantly during app testing.
  self.enabled = false if Rails.env.development?
end
