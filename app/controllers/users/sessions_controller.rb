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

    def verify_turnstile!
      return if smoke_login_bypass?
      return if TurnstileVerifier.verify(params['cf-turnstile-response'], remoteip: request.remote_ip)

      redirect_to root_path(auth: 'login'),
                  alert: 'Please complete the verification challenge and try again.'
    end

    # Lets the dedicated smoke-test account log in without solving Turnstile.
    # Requires BOTH a constant-time match on the shared secret header AND that
    # the login is for the configured smoke email, so a leaked token only ever
    # grants the throwaway account — nothing else. Inert unless both env vars
    # are set (they are not in normal prod/dev/test).
    def smoke_login_bypass?
      return false unless smoke_secret && smoke_email
      return false unless valid_smoke_token? && smoke_email_login?

      Rails.logger.warn("[smoke] Turnstile bypass used for #{smoke_email} from #{request.remote_ip}")
      true
    end

    # ENV first, then committed credentials — mirrors TurnstileVerifier.
    def smoke_secret
      ENV['SMOKE_TEST_TOKEN'].presence || Rails.application.credentials.SMOKE_TEST_TOKEN.presence
    end

    def smoke_email
      ENV['SMOKE_TEST_EMAIL'].presence || Rails.application.credentials.SMOKE_TEST_EMAIL.presence
    end

    def valid_smoke_token?
      provided = request.headers['X-Smoke-Test-Token'].to_s
      ActiveSupport::SecurityUtils.secure_compare(provided, smoke_secret)
    end

    def smoke_email_login?
      params.dig(:user, :email).to_s.strip.casecmp?(smoke_email.strip)
    end
  end
end
