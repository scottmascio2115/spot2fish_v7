# frozen_string_literal: true

class SpotTrip < ActiveRecord::Base
  belongs_to :spot
  belongs_to :trip
end
