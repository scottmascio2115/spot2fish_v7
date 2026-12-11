# frozen_string_literal: true

class TripsController < ApplicationController
  before_action :set_trip, only: %i[show destroy]

  # Each trip renders its spots as full spot cards (owners, likes, comment
  # thread), so eager-load what the card reads and batch the comment lookups
  # for every spot on the page.
  def index
    @trips = current_user.trips.ordered
                         .includes(spots: [:likes, :spot_shares, { users: { avatar_attachment: :blob } }])
    @comment_preload = CommentPreload.new(@trips.flat_map(&:spots).uniq, viewer: current_user)
  end

  def new
    @trip = Trip.new
    @trip.spots.build
  end

  def show; end

  def create
    @trip = build_trip

    if @trip.save
      add_spots_to_trip(@trip.reload)
      add_emails_to_trip(@trip.reload)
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
    current_user.trips.build(trip_params.merge(user_ids: [current_user.id]))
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
    spot_attributes&.values&.map { |param| param[:id] }
  end

  ## ADD EMAILS TO TRIP
  def add_emails_to_trip(trip)
    return true unless participant_emails.present? && valid_participant_emails?

    parsed_participant_emails.each do |email|
      trip.trip_emails.create(email:)
    end
  end

  def parsed_participant_emails
    return [] unless participant_emails.present?

    participant_emails.split(',').map(&:strip)
  end

  def valid_participant_emails?
    return false unless parsed_participant_emails.present?

    parsed_participant_emails.all? { |email| valid_email?(email) }
  end

  def valid_email?(email)
    pattern = /\A[\w+\-.]+@[a-z\d\-.]+\.[a-z]+\z/i
    email =~ pattern
  end

  def participant_emails
    params.dig(:trip, :emails)
  end
  ###

  def set_trip
    @trip = current_user.trips.find(params[:id])
  end
end
