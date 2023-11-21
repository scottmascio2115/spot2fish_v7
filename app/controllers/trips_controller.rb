# frozen_string_literal: true

class TripsController < ApplicationController

  def new
    @trip = Trip.new
  end
end
