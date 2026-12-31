# frozen_string_literal: true

# The catch form's half of S2F-200, for CatchesController#create. Any format
# may carry a top-level client_uuid (a malformed one is ignored on a page
# form), and a repeat logs nothing, also when the catch was deleted since
# (S2F-205). As JSON it is a catch the phone sends
# itself, answered as ClientCatchAnswers describes.
#
# And the form's times (S2F-230): "When?" is the phone's own time, in the zone
# the form sent or the catch was logged in (rules in CatchTime).
module CatchFormFromPhone
  extend ActiveSupport::Concern
  include CatchCards
  include ClientCatchAnswers

  ALREADY_SAVED = 'This catch was already saved. Open it to make changes.'
  DELETED = 'This catch was deleted, so it was not logged again. To log it, start a new catch.'

  included do
    before_action :check_catch_sender, if: -> { action_name == 'create' && request.format.json? }
    before_action :confirm_saved_catch, if: -> { action_name == 'create' }
  end

  private

  def build_catch
    @catch = current_user.catches.build(new_catch_params)
    @catch.client_uuid = client_uuid
    mark_logged_via
  end

  # A new catch's "When?" is read in the zone the form sent (S2F-230), whatever
  # the flag: a form opened before the flag went off would save hours off.
  def new_catch_params
    zone = CatchTime.zone_name(params.require(:catch).permit(:caught_at_zone)[:caught_at_zone])
    read_when(catch_params, zone).merge(caught_at_zone: zone)
  end

  # An edit is read in the zone the catch was logged in; it never takes another.
  # "When?" as the form showed it is no change: it has no seconds, and cannot
  # say which 1:30 AM it is on the night the clocks go back.
  def changed_catch_params
    permitted = catch_params
    permitted.delete(:caught_at) if permitted[:caught_at] == CatchTime.field_text(@catch)
    read_when(permitted, @catch.caught_at_zone)
  end

  def read_when(permitted, zone)
    permitted[:caught_at] = CatchTime.read(permitted[:caught_at], zone) if permitted.key?(:caught_at)
    permitted
  end

  def save_catch = ClientCatch.once(current_user, client_uuid) { @catch.save }

  def create_from_phone
    check_sent_fields(params[:catch])
    build_catch
    mark_sent_late(params[:catch][:caught_at]) if sent_late?
    raise ClientCatch::Refused.new(:invalid, @catch.errors.full_messages) unless save_catch

    WantToTry.clear_for_catch!(@catch)
    answer_catch(:saved)
  end

  # catch_params blanks a spot that is not the angler's, and a catch without a
  # spot is valid: the phone is told, instead of losing the spot silently. A
  # blank species is left to the validation.
  def check_sent_fields(sent)
    unless sent.is_a?(ActionController::Parameters) && sent.present?
      raise ClientCatch::Refused.new(:invalid, ['Catch is missing'])
    end

    ClientCatch.spot!(current_user, sent[:spot_id]) if sent[:spot_id].present?
    ClientCatch.fish!(sent[:fish_id]) if sent[:fish_id].present?
  end

  # Only a catch that waited on the phone gets the time rules: the form itself
  # may log one from last year. A missing time is left to the validation,
  # never guessed.
  def mark_sent_late(sent_time)
    @catch.sent_late = true
    @catch.caught_at = ClientCatch.caught_at(sent_time) if sent_time.present?
  end

  # The stream shows the card of the catch that is there, PB chip and Share
  # button included (CatchCards). With no catch there (nil), it was deleted.
  def answer_already_saved(saved)
    return answer_catch(:already_saved) if request.format.json?
    return answer_deleted unless saved

    @catch = saved
    track_personal_bests
    respond_with_saved_cards(ALREADY_SAVED)
    # From a before_action or a rescue, a format block that only sets the flash
    # renders nothing by itself.
    render :create unless performed?
  end

  # Closes the form and shows the notice: create's stream would show the card
  # of a catch that was not logged. With nothing else logged, the logbook's
  # "No catches logged yet" takes the form's place, not an empty page.
  def answer_deleted
    refresh_or_respond_with_success catches_path, DELETED
    return if performed?

    in_its_place = current_user.catches.none? ? { partial: 'catches/empty_state' } : { html: '' }
    render turbo_stream: [turbo_stream.update('new_catch', **in_its_place),
                          turbo_stream.prepend('flash', partial: 'layouts/flash_messages')]
  end
end
