# frozen_string_literal: true

# "Your shared catches" (S2F-172, flag share_recheck_note): the list the share
# re-check note opens, its "Make private" button, and the note's "Dismiss".
# With the flag off the list is hidden, but the two buttons on a page already
# open keep working. Everything is looked up among the member's own catches; another
# angler's id answers like one that does not exist.
class SharedCatchesController < ApplicationController
  # Not paged: rows would shift between pages as catches go private.
  def index
    raise ActiveRecord::RecordNotFound unless list_available?

    @catches = current_user.catches.shared_publicly.includes(:fish).ordered
  end

  # Makes one catch private. Nothing but the id comes from the request.
  # Validation is skipped so an old catch that a newer rule refuses can still be
  # hidden; callbacks run, so its trophy goes to the next eligible catch.
  # Without Turbo it goes back to the list, or to the logbook when the flag has
  # hidden the list.
  def update
    @catch = current_user.catches.find(params[:id])
    @catch.public = false
    @catch.save!(validate: false)

    respond_to do |format|
      format.turbo_stream
      format.html { redirect_to list_available? ? shared_catches_path : catches_path, status: :see_other }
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

  private

  def list_available? = FeatureFlag.enabled?(:share_recheck_note, current_user)
end
