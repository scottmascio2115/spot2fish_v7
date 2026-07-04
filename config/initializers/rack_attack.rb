# frozen_string_literal: true

# Network-level throttling for the AI endpoints. This stops rapid bursts before
# they ever reach AiController/Azure, complementing the per-user daily limits in
# AiController and the Azure-side budget/quota (see docs/azure_cost_controls.md).
class Rack::Attack
  AI_PATH_PREFIX = '/ai'

  def self.ai_request?(req)
    req.post? && req.path.start_with?(AI_PATH_PREFIX)
  end

  # Feed public-spots searches with a typed location forward-geocode via
  # Nominatim (LocationGeocoder). The cache absorbs repeats; these throttles
  # are the backstop keeping us a good Nominatim citizen ('/' also serves
  # feed#index as the authenticated root).
  def self.geocode_search_request?(req)
    req.get? && ['/', '/feed'].include?(req.path) &&
      req.params['type'] == 'public_spots' && req.params['q'].present?
  end

  def self.registration_request?(req)
    req.post? && req.path == '/users'
  end

  def self.login_request?(req)
    req.post? && req.path == '/users/sign_in'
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
    req.params.dig('user', 'email').to_s.downcase.strip.presence if login_request?(req)
  end

  self.throttled_responder = lambda do |_req|
    [429, { 'Content-Type' => 'text/plain' },
     ["Whoa, easy there — Skipper needs a breather. Please try again shortly.\n"]]
  end

  # All dev traffic comes from one IP (localhost + the iOS simulator), so the
  # per-IP login/registration caps trip constantly during app testing.
  self.enabled = false if Rails.env.development?
end
