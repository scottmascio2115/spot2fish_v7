# frozen_string_literal: true

class SpotsController < ApplicationController
  before_action :set_spot, only: %i[edit update destroy]
  before_action :set_viewable_spot, only: %i[show]
  before_action :block_suspended_poster, only: %i[create]
  before_action :load_attachable_catches, only: %i[new create edit update]

  # Two tabs: "My Spots" (your own, the default) and "Public Spots" (other
  # anglers' public honey holes — approximate coordinates only, same as the
  # feed and Discover).
  def index
    @tab = params[:tab] == 'public' ? 'public' : 'mine'
    @spots = spots_for_tab.search_by_name(params[:q])
                          .sorted(params[:sort])
                          .includes(:likes, :spot_shares, users: { avatar_attachment: :blob })
                          .page(params[:page]).per(100)
    @comment_preload = CommentPreload.new(@spots)
  end

  def show; end

  def new
    @spot = Spot.new
  end

  def create
    @spot = build_spot

    if @spot.save
      sync_catches(@spot)
      respond_to do |format|
        format.html { redirect_to spots_path, notice: 'Spot was successfully created.' }
        format.turbo_stream { flash.now[:notice] = 'Spot was successfully created.' }
      end
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit; end

  def update
    if @spot.update(spot_params)
      sync_catches(@spot)
      respond_to do |format|
        format.html { redirect_to spots_path, notice: 'Spot was successfully updated.' }
        format.turbo_stream { flash.now[:notice] = 'Spot was successfully updated.' }
      end
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @spot.destroy
    respond_to do |format|
      format.html { redirect_to spots_path, notice: 'Spot was successfully destroyed.' }
      format.turbo_stream { flash.now[:notice] = 'Spot was successfully destroyed.' }
    end
  end

  private

  def spots_for_tab
    @tab == 'public' ? public_spots_scope : current_user.spots
  end

  # Other anglers' public spots, mirroring DiscoverController's public surface:
  # never your own, never smoke-test seeds, never spots under review.
  def public_spots_scope
    Spot.public_spots.not_smoke_owned.not_under_review
        .where.not(id: current_user.spots.select(:id))
  end

  # Owner-only: editing/deleting a spot is always scoped to the current user.
  def set_spot
    @spot = current_user.spots.find(params[:id])
  end

  # Viewing: anyone the spot is visible to (owner, shared-with, or public).
  # A reported spot is hidden from everyone but its owner and admins until
  # an admin reviews it, so direct links can't reach it either.
  def set_viewable_spot
    @spot = Spot.find(params[:id])
    return redirect_to spots_path, alert: 'That spot is private.' unless @spot.viewable_by?(current_user)
    return if !@spot.under_review? || @spot.owned_by?(current_user) || current_user.admin?

    redirect_to spots_path, alert: 'That spot is under review.'
  end

  def spot_params
    permitted = params.require(:spot).permit(:name, :text, :lat, :long, :visibility, shared_user_ids: [])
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

  def build_spot
    current_user.spots.build(spot_params.merge(user_ids: [current_user.id]))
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
    Array(params.dig(:spot, :catch_ids)).reject(&:blank?).map(&:to_i)
  end
end
