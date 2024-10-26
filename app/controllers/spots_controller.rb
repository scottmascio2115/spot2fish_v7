# frozen_string_literal: true

class SpotsController < ApplicationController
  before_action :set_spot, only: %i[show edit update destroy]

  # rubocop:disable Metrics/AbcSize, Metrics/MethodLength
  def index
    if params[:sort_by] && params[:sort_by] != '0'
      @spots = current_user.spots.joins(:labels).where(labels:
                                                       { id: params[:sort_by] }).ordered.page(params[:page]).per(100)
      @spots += current_user.spots.where(color: params[:sort_by])
      render turbo_stream: turbo_stream.replace('spots', partial: 'spots/spots_partial', locals: { spots: @spots })
    elsif params[:sort_by] && params[:sort_by] == '0'
      @spots = current_user.spots.includes([:labels]).ordered.page(params[:page]).per(100)
      render turbo_stream: turbo_stream.replace('spots', partial: 'spots/spots_partial', locals: { spots: @spots })
    else
      @spots = current_user.spots.includes([:labels]).ordered.page(params[:page]).per(100)
    end
  end
  # rubocop:enable Metrics/AbcSize, Metrics/MethodLength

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
    params.require(:spot).permit(:name, :text, :lat, :long, :color, :strategy)
  end

  def build_spot
    current_user.spots.build(spot_params.merge(user_ids: [current_user.id]))
  end

  def add_label_to_spot
    labels = filtered_labels(params.dig(:spot, :labels))
    assign_spot_label_ids(labels)
    save_spot
  end

  def filtered_labels(raw_labels)
    return [] unless raw_labels.present?

    raw_labels.reject { |label| label.to_i.zero? }
  end

  def assign_spot_label_ids(filtered_labels)
    @spot.label_ids = current_user.labels.find(filtered_labels).pluck(:id)
  end

  def save_spot
    @spot.save
  end
end
