# frozen_string_literal: true

class SpotsController < ApplicationController
  before_action :set_spot, only: %i[edit update destroy]
  before_action :set_viewable_spot, only: %i[show]

  def index
    @spots = current_user.spots
                         .search_by_name(params[:q])
                         .sorted(params[:sort])
                         .page(params[:page]).per(100)
  end

  def show; end

  def new
    @spot = Spot.new
  end

  def create
    @spot = build_spot

    if @spot.save
      flash_message = 'Spot was successfully created.'
      respond_to do |format|
        format.html { redirect_to spots_path, notice: flash_message }
        format.turbo_stream { flash.now[:notice] = flash_message }
      end
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit; end

  def update
    if @spot.update(spot_params)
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

  # Owner-only: editing/deleting a spot is always scoped to the current user.
  def set_spot
    @spot = current_user.spots.find(params[:id])
  end

  # Viewing: anyone the spot is visible to (owner, shared-with, or public).
  def set_viewable_spot
    @spot = Spot.find(params[:id])
    return if @spot.viewable_by?(current_user)

    redirect_to spots_path, alert: 'That spot is private.'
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
end
