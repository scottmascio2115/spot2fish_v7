# frozen_string_literal: true

class TripUser < ActiveRecord::Base
  belongs_to :user
  belongs_to :trip
end
