# frozen_string_literal: true

class SpotsController < ApplicationController
  before_action :set_spot, only: %i[show edit update destroy]

  # rubocop:disable Metrics/AbcSize
  def index
    if params[:sort_by] && params[:sort_by] != '0'
      @spots = current_user.spots.joins(:labels).where(labels:
                                                       { id: params[:sort_by] }).ordered.page(params[:page]).per(100)
      render turbo_stream: turbo_stream.replace('spots', partial: 'spots/spots_partial', locals: { spots: @spots })
    elsif params[:sort_by] && params[:sort_by] == '0'
      @spots = current_user.spots.includes([:labels]).ordered.page(params[:page]).per(100)
      render turbo_stream: turbo_stream.replace('spots', partial: 'spots/spots_partial', locals: { spots: @spots })
    else
      @spots = current_user.spots.includes([:labels]).ordered.page(params[:page]).per(100)
    end
  end
  # rubocop:enable Metrics/AbcSize

  def show; end

  def new
    @spot = Spot.new
  end

  def create
    @spot = build_spot

    if @spot.save && add_label_to_spot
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
    if @spot.update(spot_params) && add_label_to_spot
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

  def add_label_to_spot
    labels = params[:spot][:labels]
    return true unless valid_labels?(labels)

    labels = labels.reject { |label| label.to_i.zero? }
    @spot.label_ids = current_user.labels.find(labels).pluck(:id)
    @spot.save
  end

  def valid_labels?(labels)
    labels.present? && labels.any? { |label| label.to_i.nonzero? }
  end
end
