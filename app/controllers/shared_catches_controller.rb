# frozen_string_literal: true

# "Your shared catches" (S2F-172, flag share_recheck_note): the list the share
# re-check note opens, its "Make private" button, and the note's "Dismiss".
# Only the list checks the flag, so a page already open keeps working when the
# flag goes off. Everything is looked up among the member's own catches; another
# angler's id answers like one that does not exist.
class SharedCatchesController < ApplicationController
  # Not paged: rows would shift between pages as catches go private.
  def index
    raise ActiveRecord::RecordNotFound unless FeatureFlag.enabled?(:share_recheck_note, current_user)

    @catches = current_user.catches.shared_publicly.includes(:fish).ordered
  end

  # Makes one catch private. Nothing but the id comes from the request.
  # Validation is skipped so an old catch that a newer rule refuses can still be
  # hidden; callbacks run, so its trophy goes to the next eligible catch.
  def update
    @catch = current_user.catches.find(params[:id])
    @catch.public = false
    @catch.save!(validate: false)

    respond_to do |format|
      format.turbo_stream
      format.html { redirect_to shared_catches_path, status: :see_other }
    end
  end

  # The note removes itself once this has answered (dismissible controller).
  def dismiss_note
    ShareRecheck.new(current_user).done!

    respond_to do |format|
      format.turbo_stream { head :no_content }
      format.html { redirect_back_or_to feed_path, status: :see_other }
    end
  end
end
