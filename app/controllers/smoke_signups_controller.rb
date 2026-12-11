# frozen_string_literal: true

# Two server-side steps the production smoke suite (e2e/smoke.spec.ts) cannot
# take through the browser for the throwaway account its sign-up check creates:
#
#   POST   /smoke_test/signups/confirm   confirm one such account (stands in for
#                                        the emailed link: no mail is sent to it)
#   DELETE /smoke_test/signups           delete every such account (the run's own
#                                        cleanup, and the sweep of anything a
#                                        crashed run left behind)
#
# Guards, all of which must hold:
#   * the X-Smoke-Test-Token header matches the configured secret (constant
#     time, SmokeGate.token?). Anything else, including "no secret configured",
#     gets a bare 404, the same answer as a path that does not exist;
#   * only accounts that are flagged `smoke_test` AND whose address matches the
#     reserved pattern (SmokeGate::SIGNUP_EMAIL, under `.invalid`) are ever
#     read or changed. The dedicated smoke account and every real account are
#     out of reach, whatever is sent;
#   * Rack::Attack caps requests to /smoke_test/ per IP (rack_attack.rb).
#
# No session, no cookies, nothing rendered but a count: ActionController::API.
class SmokeSignupsController < ActionController::API
  before_action :require_smoke_token

  def confirm
    email = params[:email].to_s.strip.downcase
    return head :not_found unless SmokeGate.signup_email?(email)

    user = User.smoke_signups.find_by(email: email)
    return head :not_found unless user

    user.confirm unless user.confirmed?
    head :no_content
  end

  def destroy
    removed = User.smoke_signups.to_a.each(&:destroy!).size
    Rails.logger.warn("[smoke] removed #{removed} sign-up smoke account(s)")
    render json: { removed: removed }
  end

  private

  def require_smoke_token
    head :not_found unless SmokeGate.token?(request)
  end
end
