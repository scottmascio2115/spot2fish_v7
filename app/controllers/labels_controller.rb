# frozen_string_literal: true

class LabelsController < ApplicationController
  before_action :set_spot, only: %i[new show edit update destroy]

  def show; end

  def new
    @labels = current_user.labels
  end

  def create
    @label = build_label

    if @label.save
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

  def label_params
    params.require(:label).permit(:name, :description)
  end

  def build_label
    current_user.labels.build(label_params.merge(user_id: [current_user.id]))
  end
end
