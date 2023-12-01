# frozen_string_literal: true

class TripsController < ApplicationController
  def new
    @trip = Trip.new
    @trip.spots.build
  end

  def create
    @trip = Trip.new(trip_params)

    if @trip.save && add_spots_to_trip(@trip.reload)

    else
      # Handle unsuccessful creation
    end
  end

  private

  def trip_params
    params.require(:trip).permit(
      :name,
      :start_date,
      :end_date,
    )
  end

  def spot_attributes
    params.dig(:trip, :spots_attributes)
  end

  def spot_ids
    spot_attributes&.values.map { |param| param.dig(:id) }
  end

  def add_spots_to_trip(trip)
    return true unless spot_attributes.present?
    return true unless spot_ids.reject(&:empty?).present?

    trip.spots.concat(Spot.where(id: spot_ids))
  end

  def participant_emails
    params.dig(:trip, :emails)
  end
end
