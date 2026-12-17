# frozen_string_literal: true

class TripsController < ApplicationController
  before_action :set_trip, only: %i[show destroy]
  before_action :require_deletable, only: :destroy

  # Each trip renders its spots as full spot cards (owners, likes, comment
  # thread), so eager-load what the card reads and batch the comment lookups
  # for every spot on the page.
  def index
    @trips = current_user.trips.ordered
                         .includes(spots: [:likes, :spot_shares, { users: { avatar_attachment: :blob } }])
    @comment_preload = CommentPreload.new(@trips.flat_map(&:spots).uniq, viewer: current_user)
  end

  def show; end

  def new
    @trip = Trip.new
    @trip.spots.build
  end

  def create
    @trip = build_trip

    if @trip.save
      add_spots_to_trip(@trip.reload)
      refresh_or_respond_with_success trips_path, 'Trip was successfully created.'
    else
      render :new, status: :unprocessable_content
    end
  end

  def destroy
    @trip.destroy
    refresh_or_respond_with_success trips_path, 'Trip was successfully destroyed.'
  end

  private

  def build_trip
    current_user.trips.build(trip_params.merge(user_ids: [current_user.id], creator: current_user))
  end

  def trip_params
    params.require(:trip).permit(:name, :start_date, :end_date)
  end

  def add_spots_to_trip(trip)
    return true unless spot_attributes.present? && spot_ids.reject(&:empty?).present?

    trip.spots << current_user.spots.where(id: spot_ids)
  end

  def spot_attributes
    params.dig(:trip, :spots_attributes)
  end

  def spot_ids
    spot_attributes&.values&.pluck(:id)
  end

  def set_trip
    @trip = current_user.trips.find(params[:id])
  end

  # Members who didn't create the trip can view it but not delete it. The
  # delete link submits from inside the trip's turbo-frame, where a redirect
  # would paint "Content missing" — answer turbo_stream with a flash instead.
  def require_deletable
    return if @trip.deletable_by?(current_user)

    message = 'Only the angler who created this trip can delete it.'
    respond_to do |format|
      format.turbo_stream do
        flash.now[:alert] = message
        render turbo_stream: turbo_stream.prepend('flash', partial: 'layouts/flash_messages'),
               status: :forbidden
      end
      format.html { redirect_to trip_path(@trip), alert: message }
    end
  end
end
