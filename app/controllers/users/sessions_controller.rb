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
    # `create` is Devise's inherited action.
    prepend_before_action :verify_turnstile!, only: :create # rubocop:disable Rails/LexicallyScopedActionFilter
    # Prepended so it runs while the angler is still signed in: Devise's own
    # destroy callbacks come later and end the session.
    prepend_before_action :forget_push_device, only: :destroy # rubocop:disable Rails/LexicallyScopedActionFilter

    protected

    # The iOS shell loads all five tabs at launch; while signed out each tab's
    # request writes its own session (Devise return-location, CSRF token) and
    # the parallel Set-Cookie responses race — so the sign-in form's token
    # usually belongs to a session that lost. Skip CSRF for native login only:
    # CSRF defends browsers (whose UA an attacker can't spoof) against
    # ambient-cookie forgery; the webview runs only same-origin pages, and
    # non-browser clients forging the UA carry no victim cookies.
    def verify_authenticity_token
      return if turbo_native_app? && action_name == 'create'

      super
    end

    private

    # Signing out on a phone must stop that phone receiving the account's
    # notifications ("X commented on your post") on its lock screen. The app
    # registers its push token under the session on every page
    # (Api::V1::DeviceTokensController), so the session knows which token is
    # this device's; other devices signed in to the account keep theirs.
    def forget_push_device
      token_id = session[:push_device_token_id]
      return if token_id.blank? || current_user.nil?

      current_user.device_tokens.where(id: token_id).destroy_all
    end

    def verify_turnstile!
      return if smoke_login_bypass?
      return if TurnstileVerifier.verify(params['cf-turnstile-response'], remoteip: request.remote_ip)

      redirect_to root_path(auth: 'login'),
                  alert: 'Please complete the verification challenge and try again.'
    end

    # Lets the smoke suite's accounts log in without solving Turnstile: the
    # dedicated smoke account, and the throwaway account its sign-up check
    # creates. Requires BOTH a constant-time match on the shared secret header
    # AND a smoke address (SmokeGate), so a leaked token only ever skips the
    # challenge for those accounts (it is not a password) and nothing else.
    # Inert unless the secret is configured.
    def smoke_login_bypass?
      email = params.dig(:user, :email).to_s.strip
      return false unless SmokeGate.bypass?(request, email)

      Rails.logger.warn("[smoke] Turnstile bypass used for #{email.downcase} from #{request.remote_ip}")
      true
    end
  end
end
