# frozen_string_literal: true

# Bite mode (S2F-039, flag bite_mode): when the fish are biting, pick one of
# your spots once and log each fish with one tap. Every catch is built here,
# not through CatchesController#catch_params: the client only names the
# species; the spot is one the angler owns, caught_at is now, the catch is
# private, its bait is the one the page shows (S2F-041: the `bait` param the
# angler chose, else a recent bait at the spot, else none), and it is marked
# logged_via 'bite_mode' for the admin Bite mode panel (S2F-040).
#
# A session is the angler's catches at the spot since `since` (epoch seconds
# set when the page opens and carried on every form; BiteModeSession.since).
#
# A JSON create or undo names its catch with a client_uuid (S2F-200,
# ClientCatchAnswers): there the client also sends caught_at, and neither the
# double-tap rule nor the flag applies, so turning bite_mode off cannot strand
# a fish on a phone. A UUID on any other format is ignored.
#
# A tap also says the phone's time zone (S2F-231), taken whatever the flag; the
# model drops a name it doesn't know. No answer or redirect carries it.
class BiteModeController < ApplicationController
  include ClientCatchAnswers

  # Every refusal here is a plain 404, the same answer as a spot that does
  # not exist (the app-wide handler would redirect an HTML request instead).
  rescue_from ActiveRecord::RecordNotFound, with: :bite_not_found

  before_action :check_catch_sender, if: :named_by_phone?
  before_action :confirm_saved_catch, if: :named_by_phone?, only: :create
  before_action :require_bite_mode, :set_spot, unless: :named_by_phone?
  before_action :block_suspended_poster, only: :create

  def show
    @since = BiteModeSession.since(params[:since], fallback: Time.current)
    @bite_session = BiteModeSession.new(current_user, @spot, @since)
    @species = BiteModeSpecies.for(current_user, @spot)
    @fishes = Fish.ordered
    @bait = bait
  end

  def create
    return create_named_by_phone if named_by_phone?

    fish = Fish.find(params[:fish_id])
    load_session
    respond_with_tally(@bite_session.duplicate?(fish) ? nil : log_catch(fish, caught_at: Time.current))
  end

  def undo
    return undo_named_by_phone if named_by_phone?

    load_session
    last = @bite_session.last_catch
    last&.destroy!
    respond_with_tally(last && 'Removed the last catch.')
  end

  private

  def named_by_phone? = request.format.json? && action_name.in?(%w[create undo])

  def create_named_by_phone
    @spot = ClientCatch.spot!(current_user, params[:spot_id])
    fish = ClientCatch.fish!(params[:fish_id])
    caught_at = ClientCatch.caught_at(params[:caught_at])
    load_session
    answer_with_tally(:saved, log_catch(fish, caught_at:, client_uuid:, sent_late: sent_late?))
  end

  # Only the angler's own bite-mode catch, wherever it was logged. Nothing to
  # remove is the same answer, so a lost reply can be asked for again, and an
  # undo that overtakes its create stops it (S2F-205).
  def undo_named_by_phone
    removed = ClientCatch.undo(current_user, client_uuid)
    answer_with_tally(:removed, removed && 'Removed the last catch.')
  end

  def answer_already_saved(_saved) = answer_with_tally(:already_saved)

  # The tally for the spot and session sent, left out when that spot is not
  # (or no longer) the angler's.
  def answer_with_tally(result, last_action = nil)
    @spot = current_user.spots.find_by(id: params[:spot_id].to_s)
    return answer_catch(result) unless @spot

    load_session
    tally_html = render_to_string(partial: 'bite_mode/tally', formats: :html,
                                  locals: { bite_session: @bite_session, spot: @spot, since: @since, bait:,
                                            last_action: })
    answer_catch(result, tally_html:)
  end

  # Saves the catch and returns the line that confirms it.
  def log_catch(fish, client_uuid: nil, **)
    new_catch = ClientCatch.once(current_user, client_uuid) do
      current_user.catches.create!(spot: @spot, fish: fish, public: false, bait_used: bait,
                                   logged_via: 'bite_mode', client_uuid:,
                                   caught_at_zone: params[:caught_at_zone], **)
    end
    notice = "Logged #{fish.name}."
    # S2F-084: the first fish at a spot from the "Want to try" list takes it
    # off the list; undo never puts it back.
    return notice unless WantToTry.clear_for_catch!(new_catch)

    "#{notice} First catch at a spot from your list!"
  end

  def require_bite_mode
    raise ActiveRecord::RecordNotFound unless FeatureFlag.enabled?(:bite_mode, current_user)
  end

  # Only the angler's own spots (co-owners included), the same rule as
  # CatchesController#catch_params. Anything else is not found.
  def set_spot
    @spot = current_user.spots.find(params[:spot_id])
  end

  # The bait for this session's catches: the `bait` param when the page sent
  # one (stripped, at most 100 characters, blank = no bait), else the recent
  # default from BiteModeSession#last_bait. Read once per request.
  def bait
    return @bait if defined?(@bait)

    @bait = if params.key?(:bait)
              params[:bait].to_s.strip.first(100).presence
            else
              @bite_session.last_bait
            end
  end

  # The bait as the bite page's forms and redirects carry it: '' when the
  # angler chose none, so a reload keeps that choice; nil (left out of the
  # URL) only when there is no bait and none was chosen.
  def bait_param
    params.key?(:bait) ? bait.to_s : bait
  end

  def load_session
    @since = BiteModeSession.since(params[:since], fallback: BiteModeSession::MAX_AGE.ago)
    @bite_session = BiteModeSession.new(current_user, @spot, @since)
  end

  # The web stays on the page and swaps the tally, which carries `notice` as
  # one line (S2F-042: never a snackbar, so quick taps cannot stack them over
  # the buttons); the iOS app and plain HTML go back to the bite page for the
  # same session, whose tally already shows the change.
  def respond_with_tally(notice)
    back = bite_catches_path(spot_id: @spot.id, since: @since.to_i, bait: bait_param)
    return redirect_to(back, status: :see_other) if turbo_native_app?

    respond_to do |format|
      format.turbo_stream { @last_action = notice }
      format.html { redirect_to back, status: :see_other }
    end
  end

  def bite_not_found
    respond_to do |format|
      format.turbo_stream do
        flash.now[:alert] = 'Record not found'
        render turbo_stream: turbo_stream.prepend('flash', partial: 'layouts/flash_messages'), status: :not_found
      end
      format.any { render 'errors/not_found', status: :not_found, formats: :html }
    end
  end
end
