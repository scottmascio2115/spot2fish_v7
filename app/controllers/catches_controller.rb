# frozen_string_literal: true

# An angler's catch log: record what you landed at one of your spots. Catches
# are private by default; marking one public surfaces it in the feed (where it
# can be liked and flagged like posts and spots).
#
# A new catch may carry the UUID the phone gave it, and may be sent as JSON
# (S2F-200, CatchFormFromPhone).
class CatchesController < ApplicationController
  include CatchFormFromPhone

  before_action :set_catch, only: %i[edit update destroy]
  before_action :set_viewable_catch, only: %i[show]
  before_action :load_form_collections, only: %i[new create edit update]
  before_action :block_suspended_poster, only: %i[create]
  # S2F-150: the species' PB winners before the save or delete (PersonalBests::Change).
  before_action :track_personal_bests, only: %i[create update destroy]

  def index
    @catches = current_user.catches
                           .includes(:fish, :spot, :likes).with_attached_photo
                           .ordered
                           .page(params[:page]).per(20)
    @personal_bests = PersonalBests.for_owner(current_user, @catches)
    # S2F-151: never on a frame request (paging the catches frame): Turbo keeps
    # only that frame, and the Your species list sits outside it.
    @species_summary = PersonalBests.species_summary_for(current_user, @catches) unless turbo_frame_request?
  end

  # The PB chip for any viewer the catch is viewable to, ranked as that viewer
  # may know it (S2F-152: others rank on public, not-under-review catches).
  def show = (@personal_bests = PersonalBests.for_viewer(current_user, [@catch]))

  # "Log a catch here" (spot page) links to ?spot_id=<id>. Only one of your
  # own spots is preselected; any other id silently gives the plain form, so
  # ids cannot be probed.
  #
  # Its from=spot_patterns rides in a hidden top-level field (@from), so a
  # catch saved from the link is marked for the admin What works here panel.
  #
  # With smart_catch_form (S2F-100) it also opens on the spot of the angler's
  # own catch from the last 12 hours (when the link chose none) and that
  # spot's recent own bait. What it prefilled rides in hidden top-level
  # prefill[...] fields (@prefill, S2F-101).
  def new
    @catch = current_user.catches.build(caught_at: Time.current)
    @from = 'spot_patterns' if from_spot_patterns?
    preselect_linked_spot
    prefill_from_recent_catches if smart_catch_form?
  end

  def edit; end

  def create
    return create_from_phone if request.format.json?

    build_catch
    if @catch.save
      flag_first_create(:catch) if current_user.catches.count == 1
      notice = 'Catch was successfully logged.'
      # S2F-084: the first catch at a spot from the "Want to try" list says so.
      notice += ' First catch at a spot from your list!' if WantToTry.clear_for_catch!(@catch)
      refresh_or_respond_with_success catches_path, with_personal_best(notice)
    else
      render :new, status: :unprocessable_content
    end
  end

  def update
    if @catch.update(catch_params)
      refresh_or_respond_with_success catches_path, with_personal_best('Catch was successfully updated.')
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    @catch.destroy
    refresh_or_respond_with_success catches_path, with_personal_best('Catch was successfully deleted.')
  end

  private

  # The species the catch has and the one the form sends (nil when the flag is off).
  def track_personal_bests
    @personal_bests = PersonalBests::Change.start(current_user, @catch&.fish_id, params[:catch].try(:dig, :fish_id))
  end

  # The success notice, plus "New personal best ..." when the save made one.
  def with_personal_best(notice) = @personal_bests ? @personal_bests.notice(notice, @catch) : notice

  # Editing/deleting a catch is always scoped to the current user.
  def set_catch = (@catch = current_user.catches.find(params[:id]))

  # Viewing: the owner, or anyone if the catch is public. A reported catch is
  # hidden from everyone but its owner and admins until reviewed. A public
  # catch answers like a missing record to either side of a block with its
  # angler.
  def set_viewable_catch
    @catch = Catch.find(params[:id])
    # Someone else's private catch answers exactly like an id that does not exist.
    raise ActiveRecord::RecordNotFound unless @catch.viewable_by?(current_user)

    hide_from_blocked!(@catch.user_id)
    redirect_to catches_path, alert: 'That catch is under review.' if hidden_for_review?(@catch)
  end

  def hidden_for_review?(catch_record)
    catch_record.under_review? && catch_record.user_id != current_user.id && !current_user.admin?
  end

  # Came from the "Log a catch here" link on the spot page (S2F-062). Set by
  # the server from the top-level `from`, never from catch_params.
  def from_spot_patterns? = params[:from] == 'spot_patterns' && FeatureFlag.enabled?(:spot_patterns, current_user)

  # The catch being created is marked for the admin count, and a failed save's
  # re-render keeps the hidden field.
  def mark_from_spot_patterns
    @from = 'spot_patterns'
    @catch.logged_via = 'spot_patterns'
  end

  # How the catch being created was logged, for the admin panels: the spot
  # page link first, then the smart catch form's prefill marker.
  def mark_logged_via
    mark_from_spot_patterns if from_spot_patterns?
    mark_from_prefill if smart_catch_form?
  end

  # A catch from a form the smart catch form prefilled (S2F-101): kept when
  # the saved spot and bait equal what was prefilled, changed otherwise
  # (SmartCatchPrefill). The link's spot_patterns marker wins. A failed save's
  # re-render keeps the hidden fields (@prefill).
  def mark_from_prefill
    @prefill = SmartCatchPrefill.from_params(params[:prefill])
    @catch.logged_via ||= @prefill&.logged_via_for(@catch)
  end

  # Your usual species on top (S2F-100) on a new catch, including a failed
  # save's re-render; never on edit.
  def load_form_collections
    @spots  = current_user.spots.ordered
    @fishes = Fish.ordered
    @usual_fish_ids = action_name.in?(%w[new create]) && smart_catch_form? ? smart_defaults.usual_fish_ids : []
  end

  def preselect_linked_spot
    return unless params[:spot_id].present? && FeatureFlag.enabled?(:spot_patterns, current_user)

    @catch.spot = current_user.spots.find_by(id: params[:spot_id])
  end

  def smart_catch_form? = FeatureFlag.enabled?(:smart_catch_form, current_user)

  def smart_defaults = (@smart_defaults ||= SmartCatchDefaults.new(current_user))

  # The spot from the angler's catch in the last 12 hours, unless the spot
  # page link chose one, then that spot's recent own bait. @prefill_baits
  # (every own spot's) lets the form move an untouched bait with the spot.
  def prefill_from_recent_catches
    unless @catch.spot
      @catch.spot = smart_defaults.recent_spot
      @prefill_spot_from_recent = @catch.spot.present?
    end
    @prefill_baits = smart_defaults.recent_baits
    @catch.bait_used = @prefill_baits[@catch.spot_id]
    # What the form opened with, for the hidden prefill[...] fields (S2F-101).
    @prefill = SmartCatchPrefill.from_catch(@catch) if @prefill_spot_from_recent || @catch.bait_used.present?
  end

  def catch_params
    permitted = params.require(:catch).permit(:fish_id, :spot_id, :weight, :length,
                                              :bait_used, :caught_at, :weather_conditions,
                                              :notes, :public, :photo)
    # Never trust the spot id from the form: you can only log a catch at one of
    # your own spots. Only touch it when the form actually sent one (so partial
    # updates keep the existing spot); blanking an unowned id fails validation.
    permitted[:spot_id] = nil if permitted.key?(:spot_id) && !current_user.spots.exists?(id: permitted[:spot_id])
    permitted
  end
end
