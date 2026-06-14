# frozen_string_literal: true

class SpotsController < ApplicationController
  before_action :set_spot, only: %i[show edit update destroy]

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

  def set_spot
    @spot = current_user.spots.find(params[:id])
  end

  def spot_params
    params.require(:spot).permit(:name, :text, :lat, :long)
  end

  def build_spot
    current_user.spots.build(spot_params.merge(user_ids: [current_user.id]))
  end
end
