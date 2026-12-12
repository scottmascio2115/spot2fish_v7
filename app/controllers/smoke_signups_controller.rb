# frozen_string_literal: true

# Two server-side steps the production smoke suite (e2e/smoke.spec.ts) cannot
# take through the browser for the throwaway account its sign-up check creates:
#
#   POST   /smoke_test/signups/confirm   confirm one such account (stands in for
#                                        the emailed link: no mail is sent to it)
#   DELETE /smoke_test/signups           with `email`: delete that one account
#                                        (a run's own cleanup). Without: delete
#                                        the accounts older than STALE_AFTER,
#                                        which only a crashed run leaves behind.
#                                        Two runs at once (a scheduled one and
#                                        a post-deploy one) therefore never
#                                        delete each other's account mid-check.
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
  # Far longer than a run keeps its account (the check takes under a minute).
  STALE_AFTER = 30.minutes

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
    removed = removable_signups.to_a.each(&:destroy!).size
    Rails.logger.warn("[smoke] removed #{removed} sign-up smoke account(s)")
    render json: { removed: removed }
  end

  private

  def removable_signups
    return User.smoke_signups.where(created_at: ...STALE_AFTER.ago) unless params.key?(:email)

    email = params[:email].to_s.strip.downcase
    SmokeGate.signup_email?(email) ? User.smoke_signups.where(email: email) : User.none
  end

  def require_smoke_token
    head :not_found unless SmokeGate.token?(request)
  end
end
