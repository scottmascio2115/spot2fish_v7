# frozen_string_literal: true

class LabelsController < ApplicationController
  before_action :set_spot, only: %i[new create]

  def new
    @labels = current_user.labels
  end

  def create
    label = find_label

    if add_label_to_spot(label)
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

  def find_label
    current_user.labels.find(params[:spot][:labels])
  end

  def add_label_to_spot(label)
    @spot.labels << label
  end
end
