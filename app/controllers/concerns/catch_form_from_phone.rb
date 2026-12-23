# frozen_string_literal: true

# The catch form's half of S2F-200, for CatchesController#create. Any format
# may carry a top-level client_uuid (a malformed one is ignored on a page
# form), and a repeat logs nothing. As JSON it is a catch the phone sends
# itself, answered as ClientCatchAnswers describes.
module CatchFormFromPhone
  extend ActiveSupport::Concern
  include ClientCatchAnswers

  included do
    before_action :check_catch_sender, if: -> { action_name == 'create' && request.format.json? }
    before_action :confirm_saved_catch, if: -> { action_name == 'create' }
  end

  private

  def build_catch
    @catch = current_user.catches.build(catch_params)
    @catch.client_uuid = client_uuid
    mark_logged_via
  end

  def create_from_phone
    check_sent_fields(params[:catch])
    build_catch
    mark_sent_late(params[:catch][:caught_at]) if sent_late?
    raise ClientCatch::Refused.new(:invalid, @catch.errors.full_messages) unless @catch.save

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

  # The stream shows the card of the catch that is there, PB chip included.
  def answer_already_saved(saved)
    return answer_catch(:already_saved) if request.format.json?

    @catch = saved
    track_personal_bests
    refresh_or_respond_with_success catches_path,
                                    with_personal_best('This catch was already saved. Open it to make changes.')
    # From a before_action or a rescue, a format block that only sets the flash
    # renders nothing by itself.
    render :create unless performed?
  end
end
