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
class BiteModeController < ApplicationController
  # Every refusal here is a plain 404, the same answer as a spot that does
  # not exist (the app-wide handler would redirect an HTML request instead).
  rescue_from ActiveRecord::RecordNotFound, with: :bite_not_found

  before_action :require_bite_mode
  before_action :set_spot
  before_action :block_suspended_poster, only: :create

  def show
    @since = BiteModeSession.since(params[:since], fallback: Time.current)
    @bite_session = BiteModeSession.new(current_user, @spot, @since)
    @species = BiteModeSpecies.for(current_user, @spot)
    @fishes = Fish.ordered
    @bait = bait
  end

  def create
    fish = Fish.find(params[:fish_id])
    load_session
    notice = nil
    unless @bite_session.duplicate?(fish)
      new_catch = current_user.catches.create!(spot: @spot, fish: fish, caught_at: Time.current, public: false,
                                               bait_used: bait, logged_via: 'bite_mode')
      notice = "Logged #{fish.name}."
      # S2F-084: the first fish at a spot from the "Want to try" list takes it
      # off the list; undo never puts it back.
      notice = "#{notice} First catch at a spot from your list!" if WantToTry.clear_for_catch!(new_catch)
    end
    respond_with_tally(notice)
  end

  def undo
    load_session
    last = @bite_session.last_catch
    last&.destroy!
    respond_with_tally(last && 'Removed the last catch.')
  end

  private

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
