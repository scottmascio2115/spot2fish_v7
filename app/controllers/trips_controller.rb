# frozen_string_literal: true

class TripsController < ApplicationController
  before_action :set_trip, only: %i[show destroy forecast]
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

  # The trip page's lazy Forecast frame (trips/_forecast_card). Members only:
  # set_trip finds the trip among the viewer's own, so anyone else gets a 404.
  # The trip page only links it for a trip under way or within 7 days; asked
  # for outside that window it is a 404 too, without a call to NWS. A frame
  # that renders marks the member as shown, for the admin Trip forecast panel.
  def forecast
    return head :not_found unless FeatureFlag.enabled?(:trip_forecast, current_user)

    @forecast = TripForecast.new(@trip)
    return head :not_found unless @forecast.window == :soon

    TripForecast.mark_shown!(current_user)
    render :forecast, layout: false
  end

  def new
    @trip = Trip.new
    @trip.spots.build
  end

  def create
    @trip = build_trip

    if @trip.save
      add_spots_to_trip(@trip.reload)
      # With trip_form_without_emails on, a stray trip[emails] is silently ignored.
      add_emails_to_trip(@trip.reload) unless FeatureFlag.enabled?(:trip_form_without_emails, current_user)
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

  ## ADD EMAILS TO TRIP
  def add_emails_to_trip(trip)
    return true unless participant_emails.present? && valid_participant_emails?

    parsed_participant_emails.each do |email|
      trip.trip_emails.create(email:)
    end
  end

  def parsed_participant_emails
    return [] if participant_emails.blank?

    participant_emails.split(',').map(&:strip)
  end

  def valid_participant_emails?
    return false if parsed_participant_emails.blank?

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

  # The forecast frame answers a trip that isn't the viewer's with a plain 404
  # (the frame shows Turbo's default), not the app's redirect to Spots.
  def record_not_found
    return head :not_found if action_name == 'forecast'

    super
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
