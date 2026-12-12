# frozen_string_literal: true

class SpotTrip < ApplicationRecord
  belongs_to :spot
  belongs_to :trip
end
