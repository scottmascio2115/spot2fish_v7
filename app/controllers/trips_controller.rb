# frozen_string_literal: true

class TripsController < ApplicationController
  before_action :set_trip, only: %i[show destroy]

  def index
    @trips = current_user.trips.ordered
  end

  def new
    @trip = Trip.new
    @trip.spots.build
  end

  def show; end

  def create
    @trip = build_trip

    if @trip.save && add_spots_to_trip(@trip.reload)
      flash_message = 'Trip was successfully created.'
      respond_to do |format|
        format.html { redirect_to trips_path }
        format.turbo_stream { flash.now[:notice] = flash_message }
      end
    else
      render :new, status: :unprocessable_entity
    end
  end

  def destroy
    @trip.destroy
    respond_to do |format|
      format.html { redirect_to trips_path, notice: 'Trip was successfully destroyed.' }
      format.turbo_stream { flash.now[:notice] = 'Trip was successfully destroyed.' }
    end
  end

  private

  def build_trip
    current_user.trips.build(trip_params.merge(user_ids: [current_user.id]))
  end

  def trip_params
    params.require(:trip).permit(:name, :start_date, :end_date)
  end

  def add_spots_to_trip(trip)
    return true unless spot_attributes.present? && spot_ids.reject(&:empty?).present?

    trip.spots.concat(current_user.spots.where(id: spot_ids))
  end

  def spot_attributes
    params.dig(:trip, :spots_attributes)
  end

  def spot_ids
    spot_attributes&.values&.map { |param| param[:id] }
  end

  def participant_emails
    params.dig(:trip, :emails)
  end

  def set_trip
    @trip = current_user.trips.find(params[:id])
  end
end
