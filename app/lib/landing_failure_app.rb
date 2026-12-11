# frozen_string_literal: true

# Sends *failed login attempts* (bad/expired credentials) back to the landing
# page with the login tab open, so the "invalid email or password" flash
# surfaces inline on home#index instead of the standalone Devise sign-in page.
#
# Devise recalls (re-renders) sessions#new on a navigational login failure, so
# overriding `redirect_url` alone isn't enough — we also force a redirect for
# those failures. Plain unauthenticated access to a protected page (no
# credentials submitted) still falls through to Devise's default behaviour.
class LandingFailureApp < Devise::FailureApp
  LOGIN_FAILURE_MESSAGES = %i[invalid inactive locked last_attempt not_found_in_database].freeze

  def respond
    redirect_to_landing? ? redirect : super
  end

  def redirect_url
    redirect_to_landing? ? root_path(auth: 'login') : super
  end

  private

  def redirect_to_landing?
    scope == :user && LOGIN_FAILURE_MESSAGES.include?(warden_message)
  end
end
