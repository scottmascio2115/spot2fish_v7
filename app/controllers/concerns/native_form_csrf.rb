# frozen_string_literal: true

# CSRF carve-out for the signed-out account forms the iOS shell shows: sign
# in, sign up, "Forgot your password?" and "Resend confirmation".
#
# The shell loads all five tabs at launch; while signed out each tab's request
# writes its own session (Devise return-location, CSRF token) and the parallel
# Set-Cookie responses race, so the token on one of these forms usually
# belongs to a session that lost. Verified, the POST is refused as an expired
# session (ApplicationController#session_expired) and nothing happens: no
# sign-in, no account, no email. So the listed actions skip verification for
# native requests only. CSRF defends browsers (whose UA an attacker can't
# spoof) against ambient-cookie forgery; the webview runs only same-origin
# pages, and non-browser clients forging the UA carry no victim cookies.
# Turnstile, the honeypot and rack-attack's throttles still gate the actions.
module NativeFormCsrf
  extend ActiveSupport::Concern

  class_methods do
    # Names the actions whose native requests skip CSRF. Every class that
    # includes this concern calls it once.
    def skip_csrf_for_native(*actions)
      names = actions.map(&:to_s).freeze
      define_method(:native_csrf_free_action?) { names.include?(action_name) }
      private :native_csrf_free_action?
    end
  end

  protected

  def verify_authenticity_token
    return if turbo_native_app? && native_csrf_free_action?

    super
  end
end
