# frozen_string_literal: true

# The one place that decides whether a request comes from the automated
# end-to-end smoke suite (e2e/), and which accounts that suite may touch.
#
# Two kinds of smoke account exist:
#   * the dedicated, long-lived one (SMOKE_TEST_EMAIL, `rake smoke_test:setup`);
#   * throwaway sign-up accounts the suite creates and deletes within a run to
#     prove the sign-up form works. Their addresses follow SIGNUP_EMAIL: a
#     fixed prefix, 16 hex digits, and a domain under `.invalid`, the top-level
#     domain RFC 2606 reserves so that it can never resolve or receive mail.
#
# Everything the suite is allowed that a visitor is not (skipping Turnstile,
# confirming or deleting a sign-up account) requires the shared secret in the
# X-Smoke-Test-Token header, compared in constant time, AND an address of one
# of those two kinds. The token alone unlocks nothing for a real account, and
# with no secret configured every check here is false.
module SmokeGate
  HEADER = 'X-Smoke-Test-Token'
  SIGNUP_DOMAIN = 'spot2fish-smoke.invalid'
  SIGNUP_EMAIL = /\Asmoke-signup-[0-9a-f]{16}@spot2fish-smoke\.invalid\z/
  # The same pattern for Postgres (`email ~ ...`).
  SIGNUP_EMAIL_SQL = '^smoke-signup-[0-9a-f]{16}@spot2fish-smoke\.invalid$'
  SIGNUP_EMAIL_LIKE = "smoke-signup-%@#{SIGNUP_DOMAIN}".freeze

  module_function

  # ENV first, then committed credentials: mirrors TurnstileVerifier.
  def secret
    ENV['SMOKE_TEST_TOKEN'].presence || Rails.application.credentials.SMOKE_TEST_TOKEN.presence
  end

  def account_email
    ENV['SMOKE_TEST_EMAIL'].presence || Rails.application.credentials.SMOKE_TEST_EMAIL.presence
  end

  # True when the request carries the configured secret. Both sides are hashed
  # first, so the comparison takes the same time whatever was sent, including
  # its length.
  def token?(request)
    expected = secret
    return false if expected.blank?

    provided = request.headers[HEADER].to_s
    ActiveSupport::SecurityUtils.secure_compare(Digest::SHA256.hexdigest(provided), Digest::SHA256.hexdigest(expected))
  end

  # An address reserved for the suite's throwaway sign-up accounts.
  def signup_email?(email)
    email.to_s.strip.downcase.match?(SIGNUP_EMAIL)
  end

  # The dedicated smoke account's address.
  def account_email?(email)
    configured = account_email
    configured.present? && email.to_s.strip.casecmp?(configured.strip)
  end

  # The request may skip Turnstile for this address: right token, and the
  # address is a smoke address of either kind.
  def bypass?(request, email)
    token?(request) && (account_email?(email) || signup_email?(email))
  end

  # The request is the suite creating a throwaway sign-up account.
  def signup?(request, email)
    token?(request) && signup_email?(email)
  end
end
