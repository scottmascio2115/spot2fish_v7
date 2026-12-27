# frozen_string_literal: true

module Users
  # Custom Devise registrations controller that enforces the COPPA age gate:
  # applicants under MIN_AGE are turned away before any account or PII is stored.
  class RegistrationsController < Devise::RegistrationsController
    # Honeypot trap (gem fills params[:subtitle]); bots that complete it are
    # silently rejected before we do any real work.
    invisible_captcha only: [:create], honeypot: :subtitle

    # Same native-app CSRF carve-out as Users::SessionsController (see
    # NativeFormCsrf). Turnstile + honeypot still gate the action.
    include NativeFormCsrf

    skip_csrf_for_native :create

    # Where the new angler came from, kept in the session until the account is
    # saved so a refused attempt does not lose it.
    include SignupRef

    def new
      remember_signup_ref(params[:ref])
      super
    end

    def create
      if too_young?
        redirect_to root_path, alert: "Sorry, you're not eligible to create an account."
        return
      end

      unless turnstile_verified?
        build_resource(sign_up_params)
        resource.errors.add(:base, 'Please complete the verification challenge and try again.')
        return respond_with(resource)
      end

      super { |user| account_created(user) if user.persisted? }
    end

    private

    # A smoke sign-up account stays out of the social graph: it follows
    # nobody and the founder does not follow it back.
    def account_created(user)
      take_signup_ref
      connect_new_angler(user) unless user.smoke_test?
    end

    # Seed the new angler's social graph in the background: they follow the
    # founder + guides, and the founder becomes the first account to follow them
    # back. Done inline it cost about a second per sign-up (Sentry N+1).
    def connect_new_angler(user)
      ConnectNewAnglerJob.perform_later(user.id)
    end

    # The production smoke suite walks this form every day (e2e/smoke.spec.ts).
    # With the smoke token AND an address on the reserved sign-up pattern
    # (SmokeGate) the request skips Turnstile and the account is flagged
    # `smoke_test`, which keeps it out of every listing and metric and stops
    # all mail to it. Without the token the reserved pattern is refused by a
    # User validation, and any other address takes the normal path.
    def smoke_signup?
      SmokeGate.signup?(request, params.dig(:user, :email))
    end

    def turnstile_verified?
      return true if smoke_signup?

      TurnstileVerifier.verify(params['cf-turnstile-response'], remoteip: request.remote_ip)
    end

    # On a failed sign-up, re-render the landing page (with the invalid resource)
    # so field errors show inline instead of bouncing to a separate auth page.
    # Only the create action diverts; `new`/`edit`/`update` fall through to Devise
    # (Devise's `new` also calls respond_with with an unpersisted resource).
    def respond_with(resource, _opts = {})
      return super unless action_name == 'create' && !resource.persisted?
      # Native presents sign-up as a modal, so Devise's default (the standalone
      # devise/registrations/new form, 422) belongs there — not the full
      # marketing landing page painted inside the modal.
      return super if turbo_native_app?

      @signup_resource = resource
      render template: 'home/index', layout: 'home'
    end

    def build_resource(hash = {})
      super
      resource.age_gated = true
      return unless action_name == 'create'

      resource.signup_source = signup_ref
      resource.smoke_test = true if smoke_signup?
    end

    def too_young?
      birthdate = parse_birthdate(sign_up_params[:birthdate])
      return false if birthdate.nil?

      User.new(birthdate: birthdate).age < User::MIN_AGE
    end

    def parse_birthdate(value)
      return value if value.is_a?(Date)

      Date.parse(value.to_s)
    rescue ArgumentError, TypeError
      nil
    end
  end
end
