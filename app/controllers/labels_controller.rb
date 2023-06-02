# frozen_string_literal: true

class LabelsController < ApplicationController
  before_action :set_spot, only: %i[new create]

  def new
    @labels = current_user.labels
  end

  def create
    label = current_user.labels.find(params[:spot].dig(:labels))

    if @spot.labels << label
      respond_to do |format|
        format.html { redirect_to spots_path }
        format.turbo_stream { flash.now[:notice] = 'Label was successfully added to spot.' }
      end
    else
      render :new, status: :unprocessable_entity
    end
  end

  def destroy
    @label = current_user.labels.find(params[:id])
    @label.destroy

    respond_to do |format|
      format.html { redirect_to spots_path }
      format.turbo_stream { flash.now[:notice] = 'Label was successfully destroyed.' }
    end
  end

  private

  def set_spot
    @spot = Spot.find(params[:spot_id])
  end
end
