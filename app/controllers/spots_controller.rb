# frozen_string_literal: true

class SpotsController < ApplicationController # rubocop:disable Metrics/ClassLength -- owner CRUD plus viewability and report-hiding guards; size only, no split idea filed yet
  before_action :set_spot, only: %i[edit update destroy]
  before_action :set_viewable_spot, only: %i[show]
  before_action :block_suspended_poster, only: %i[create quick]
  before_action :load_attachable_catches, only: %i[new create edit update]

  SPOT_ATTRIBUTES = [:name, :text, :lat, :long, :visibility, :want_to_try, { shared_user_ids: [] }].freeze

  # Two tabs: "My Spots" (your own, the default) and "Public Spots" (other
  # anglers' public honey holes — approximate coordinates only, same as the
  # feed and Discover).
  def index
    @tab = params[:tab] == 'public' ? 'public' : 'mine'
    @spots = listed_spots
    @comment_preload = CommentPreload.new(@spots, viewer: current_user)
  end

  # "What works here" (S2F-062): an owner shown the panel is recorded for the
  # admin count (at most one UPDATE, hourly). "Light and moon" (S2F-221): the
  # same for an owner shown the card at this spot (one UPDATE, which matches a
  # row at most every 48 hours).
  def show
    SpotPatterns.mark_shown!(current_user, @spot)
    LightTimes.mark_shown!(current_user, @spot)
  end

  def new
    @spot = Spot.new
  end

  def edit; end

  def create
    @spot = build_spot

    if @spot.save
      sync_catches(@spot)
      respond_to_created_spot
    else
      render :new, status: :unprocessable_content
    end
  end

  # One-tap "mark my spot" from the iOS app: create a private spot from the
  # device's GPS fix alone (no form). The client (bridge--geolocation#mark)
  # POSTs only :lat/:long; we supply a timestamped placeholder name so the
  # angler can keep fishing and rename/enrich the spot later. On success we
  # send them to the new spot's show page (rename is one tap away). Close to a
  # spot they already have, nothing is saved: they land on that spot's page,
  # which offers bite mode there, or this same action with new_spot set.
  def quick
    @spot = build_quick_spot
    return redirect_to spots_path, alert: "Couldn't mark this spot — your location wasn't available." unless @spot
    return if offered_saved_spot?

    if @spot.save
      # Signal the show page to surface an autofocused inline rename field so the
      # placeholder "Quick Spot <time>" name is one keystroke away from meaningful.
      flash[:quick_marked] = true
      redirect_to spot_path(@spot), notice: 'Spot marked — give it a name below.'
    else
      redirect_to spots_path, alert: "Couldn't mark this spot. Please try again."
    end
  end

  def update
    if @spot.update(spot_params)
      sync_catches(@spot)
      refresh_or_respond_with_success spots_path, 'Spot was successfully updated.'
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    @spot.destroy
    refresh_or_respond_with_success spots_path, 'Spot was successfully destroyed.'
  end

  private

  def listed_spots
    filtered(spots_for_tab).search_by_name(params[:q])
                           .sorted(params[:sort])
                           .includes(:likes, :spot_shares, users: { avatar_attachment: :blob })
                           .page(params[:page]).per(100)
  end

  def spots_for_tab
    @tab == 'public' ? public_spots_scope : current_user.spots
  end

  # "Want to try" (S2F-083): My Spots narrowed to the angler's own marked
  # spots. The Public Spots tab, and an angler without the flag, ignore it.
  def filtered(scope)
    return scope unless @tab == 'mine' && WantToTry.enabled?(current_user)

    @filter = params[:filter] == WantToTry::FILTER ? WantToTry::FILTER : nil
    WantToTry.filter(scope, @filter)
  end

  # Other anglers' public spots, mirroring DiscoverController's public surface:
  # never your own, never smoke-test seeds, never spots under review, never
  # those of an angler you have a block with (their page would not open).
  def public_spots_scope
    Spot.public_spots.not_smoke_owned.not_under_review
        .where.not(id: current_user.spots.select(:id))
        .where.not(id: UserSpot.spot_ids_of(current_user.blocked_either_way_ids))
  end

  # Owner-only: editing/deleting a spot is always scoped to the current user.
  def set_spot
    @spot = current_user.spots.find(params[:id])
  end

  # Viewing: anyone the spot is visible to (owner, shared-with, or public).
  # A reported spot is hidden from everyone but its owner and admins until
  # an admin reviews it, so direct links can't reach it either. A spot the
  # viewer could otherwise see answers like a missing record when there is a
  # block, either way, with one of its owners (a co-owner keeps their own spot).
  def set_viewable_spot
    @spot = Spot.find(params[:id])
    # Someone else's private spot answers exactly like an id that does not
    # exist, so probing ids cannot tell which ones are a spot.
    raise ActiveRecord::RecordNotFound unless @spot.viewable_by?(current_user)

    hide_from_blocked!(@spot.user_ids) unless @spot.owned_by?(current_user)
    redirect_to spots_path, alert: 'That spot is under review.' if hidden_for_review?(@spot)
  end

  def hidden_for_review?(spot)
    spot.under_review? && !spot.owned_by?(current_user) && !current_user.admin?
  end

  def spot_params
    permitted = without_unflagged_mark(params.require(:spot).permit(*SPOT_ATTRIBUTES))
    # A form that does not send the visibility (the quick-rename field on the
    # show page sends the name alone) is not changing who the spot is shared
    # with: leave the shares as they are, and never take an id list on its own.
    return permitted.except(:shared_user_ids) unless permitted.key?(:visibility)

    # A spot is only shared with people the owner actually follows, and only
    # when its visibility is "shared". Never trust the raw id list from the form.
    permitted[:shared_user_ids] =
      if permitted[:visibility] == 'shared'
        Array(permitted[:shared_user_ids]).map(&:to_i) & current_user.following.ids
      else
        []
      end
    permitted
  end

  # Without the flag the "Want to try" mark is not the angler's to set
  # (S2F-083). A form that does not send it (the quick rename) leaves it as is.
  def without_unflagged_mark(permitted)
    WantToTry.enabled?(current_user) ? permitted : permitted.except(:want_to_try)
  end

  # The form on the spots index sits in the "new_spot" frame and is answered
  # with a Turbo Stream that adds the card to the list. Opened as its own page
  # (/spots/new) there is no list to add to, and that stream would only empty
  # the form: the standalone form asks for a full visit to the index instead.
  def respond_to_created_spot
    first = current_user.spots.one?
    if params[:standalone].present? && !turbo_native_app?
      flash[:first_create] = 'spot' if first
      redirect_to spots_path, notice: 'Spot was successfully created.', status: :see_other
    else
      flag_first_create(:spot) if first
      refresh_or_respond_with_success spots_path, 'Spot was successfully created.'
    end
  end

  def build_spot
    current_user.spots.build(spot_params.merge(user_ids: [current_user.id]))
  end

  # Build (but don't save) a private quick spot from the POSTed :lat/:long, or
  # return nil when either coordinate is missing/invalid so the caller can send
  # back a non-blocking alert instead of raising.
  def build_quick_spot
    lat = parse_coordinate(params[:lat], -90.0, 90.0)
    long = parse_coordinate(params[:long], -180.0, 180.0)
    return nil if lat.nil? || long.nil?

    current_user.spots.build(
      lat: lat, long: long, name: default_quick_name,
      visibility: 'private_spot', user_ids: [current_user.id]
    )
  end

  # The position goes in the flash, not the address: it is the angler's exact
  # location, and addresses end up in logs and browser history.
  def offered_saved_spot?
    return false if params[:new_spot].present?

    lat, long = params.values_at(:lat, :long).map { Float(it) } # build_quick_spot checked both
    saved = MarkSpotBiteMode.saved_spot_near(current_user, lat, long)
    return false unless saved

    flash[:marked_near] = { 'lat' => lat, 'long' => long, 'spot_id' => saved.id }
    redirect_to spot_path(saved)
    true
  end

  # Coerce a raw coordinate param into a finite float within range, or nil if
  # it's missing, unparseable, non-finite, or out of bounds. Blank strings and
  # values like "abc" become nil (Float() raises, which we rescue).
  def parse_coordinate(raw, min, max)
    value = Float(raw)
    return nil unless value.finite?
    return nil unless value.between?(min, max)

    value
  rescue ArgumentError, TypeError
    nil
  end

  # Human, timestamped placeholder that survives the spot card's `titleize`:
  # only letters and digits separated by spaces, e.g. "Quick Spot Jul 9 2 14 PM".
  def default_quick_name
    "Quick Spot #{Time.current.strftime('%b %-d %-l %M %p')}"
  end

  # Catches the user may optionally pin to this spot from the form: their own
  # spot-less catches, plus any already attached to this spot (so editing can
  # uncheck them). New spots have no id yet, so only spot-less ones qualify.
  def load_attachable_catches
    spot_id = @spot&.persisted? ? @spot.id : nil
    @attachable_catches = current_user.catches
                                      .where(spot_id: [nil, spot_id].uniq)
                                      .includes(:fish).ordered
  end

  # Pin/unpin catches to the spot based on the form's checkboxes. Scoped to the
  # owner's own catches and to ids that are safe to move (spot-less or already
  # here) so you can never reassign someone else's catch or steal one from
  # another spot. Unchecking a catch that was here detaches it (spot_id -> nil).
  def sync_catches(spot)
    return unless params[:spot]&.key?(:catch_ids)

    ids   = selected_catch_ids
    scope = current_user.catches.where(spot_id: [nil, spot.id])
    scope.where(id: ids).update_all(spot_id: spot.id)
    scope.where.not(id: ids).where(spot_id: spot.id).update_all(spot_id: nil)
  end

  def selected_catch_ids
    Array(params.dig(:spot, :catch_ids)).compact_blank.map(&:to_i)
  end
end
