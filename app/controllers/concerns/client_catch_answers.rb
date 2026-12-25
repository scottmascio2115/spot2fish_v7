# frozen_string_literal: true

# How BiteModeController and CatchesController answer a catch the phone named
# (S2F-200, rules in ClientCatch). Every JSON answer names the UUID, and a
# phone keeps a fish until one says "saved" or "already_saved":
#   { client_uuid:, result: "saved" | "already_saved" | "removed" }
#   { client_uuid:, error: "<code>" }, plus `messages` for "invalid"
# Never coordinates or a spot name.
#
# Order of checks: signed in, terms, CSRF (ApplicationController), then the
# sender, then "is it already saved?", then "was it deleted?" (S2F-205), and
# only then suspension, spot, species and time, so a catch that landed is
# always confirmed. A deleted one is "already_saved" too, and no JSON answer
# says that it was deleted. Both questions are asked again under a lock when
# the catch is saved (ClientCatch.once).
#
# The including controller defines answer_already_saved(saved_catch), given nil
# when that catch was deleted.
module ClientCatchAnswers
  extend ActiveSupport::Concern

  STATUSES = { stale_token: :unprocessable_content, other_angler: :conflict, suspended: :forbidden,
               spot_gone: :not_found, species_gone: :not_found, too_old: :unprocessable_content,
               invalid: :unprocessable_content }.freeze

  included do
    rescue_from ClientCatch::Refused, with: :refuse_catch
    rescue_from(ClientCatch::Repeated) { |repeated| answer_already_saved(repeated.saved) }
    rescue_from ActiveRecord::RecordNotUnique, with: :confirm_lost_race
  end

  private

  def client_uuid = @client_uuid ||= ClientCatch.uuid(params[:client_uuid])

  # The catch waited on the phone for signal before it was sent.
  def sent_late? = params[:late].to_s == '1'

  # A tab left open by one angler must not save into the logbook of the next
  # one to sign in, and the iOS app may send without a matching CSRF token:
  # each JSON request says whose catch it is.
  def check_catch_sender
    raise ClientCatch::Refused, :other_angler unless params[:angler_id].to_s == current_user.id.to_s
    raise ClientCatch::Refused.new(:invalid, ['Client uuid is missing or not a UUID']) unless client_uuid
  end

  def confirm_saved_catch
    repeated = ClientCatch.repeat(current_user, client_uuid)
    answer_already_saved(repeated.saved) if repeated
  end

  # The unique index refused a second catch with this UUID, and that
  # transaction is over, so the first one is there. ClientCatch.once keeps two
  # requests from getting this far; the index is the last line.
  def confirm_lost_race(error)
    confirm_saved_catch
    raise error unless performed?
  end

  def answer_catch(result, **extra)
    render json: { client_uuid: client_uuid, result: result, **extra }
  end

  def refuse_catch(refusal)
    render json: { client_uuid: client_uuid, error: refusal.code, **{ messages: refusal.messages }.compact },
           status: STATUSES.fetch(refusal.code)
  end

  # Rails checks the CSRF token before anyone is asked to sign in, so an
  # expired session arrives here too: authenticate_user! answers it with
  # Devise's 401. A signed-in angler stays signed in.
  def session_expired
    return super unless request.format.json?

    authenticate_user!
    refuse_catch(ClientCatch::Refused.new(:stale_token))
  end

  def block_suspended_poster
    return super unless request.format.json?

    raise ClientCatch::Refused, :suspended if current_user.posting_suspended?
  end
end
