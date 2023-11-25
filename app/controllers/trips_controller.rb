# frozen_string_literal: true

class TripsController < ApplicationController
  def new
    @trip = Trip.new
    @trip.spots.build
  end
end
