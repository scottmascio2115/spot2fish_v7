# frozen_string_literal: true

require 'httparty'

# Server-side verification of Cloudflare Turnstile tokens. Used to gate the
# bot-prone entry points — self-service signup and guest Skipper — before we
# create a User or spend money on an Azure call.
#
# When no secret key is configured (development, CI without keys),
# verification is skipped and returns true so local flows aren't blocked.
# Enforcement kicks in once TURNSTILE_SECRET_KEY or the :turnstile credentials
# are set, which is the case in production. A blank or whitespace-only
# variable counts as unset and falls back to the credentials. The test
# environment switches Turnstile off with config.x.turnstile_disabled
# (config/environments/test.rb), whatever the keys.
class TurnstileVerifier
  include HTTParty

  VERIFY_URL = 'https://challenges.cloudflare.com/turnstile/v0/siteverify'
  # Keep this short: a slow Cloudflare response shouldn't pin a web worker, and
  # the verification sits in the request path right before signup/Azure.
  REQUEST_TIMEOUT = 5

  def self.verify(token, remoteip: nil)
    return true unless configured?
    return false if token.blank?

    response = post(VERIFY_URL,
                    body: { secret: secret_key, response: token, remoteip: remoteip }.compact,
                    timeout: REQUEST_TIMEOUT)
    response.success? && JSON.parse(response.body)['success'] == true
  rescue StandardError => e
    # Fails closed for this request. If Cloudflare is unreachable every sign-up
    # and guest prompt is refused, so it is reported, not only logged. The
    # error is a network or parse error: it does not carry the token.
    Rails.logger.error "Turnstile verification error: #{e.message}"
    Sentry.capture_exception(e, level: :warning, tags: { source: 'turnstile' })
    false
  end

  # An unset config.x key answers an empty (truthy) options object, not nil,
  # so only an explicit true switches Turnstile off.
  def self.configured?
    Rails.configuration.x.turnstile_disabled != true && secret_key.present?
  end

  def self.site_key
    ENV.fetch('TURNSTILE_SITE_KEY', nil).presence ||
      Rails.application.credentials.dig(:turnstile, :site_key).presence
  end

  def self.secret_key
    ENV.fetch('TURNSTILE_SECRET_KEY', nil).presence ||
      Rails.application.credentials.dig(:turnstile, :secret_key).presence
  end
end
