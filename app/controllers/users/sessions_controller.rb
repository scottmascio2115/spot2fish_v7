# frozen_string_literal: true

module Users
  # Custom Devise sessions controller that gates sign-in with Cloudflare
  # Turnstile, mirroring the bot protection already on signup. A failed
  # challenge bounces back to the landing page with the login tab open
  # (consistent with LandingFailureApp's failed-login UX) before Warden
  # ever checks credentials.
  class SessionsController < Devise::SessionsController
    # Must run before Devise's prepended `allow_params_authentication!` /
    # `require_no_authentication`, which authenticate and persist the session
    # as a side effect — so a plain `before_action` would redirect the response
    # while the user was already signed in. `prepend_before_action` guarantees
    # the challenge is checked before any Warden authentication happens.
    prepend_before_action :verify_turnstile!, only: :create

    private

    def verify_turnstile!
      return if TurnstileVerifier.verify(params['cf-turnstile-response'], remoteip: request.remote_ip)

      redirect_to root_path(auth: 'login'),
                  alert: 'Please complete the verification challenge and try again.'
    end
  end
end
