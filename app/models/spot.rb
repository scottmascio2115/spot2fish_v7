# frozen_string_literal: true

class Spot < ApplicationRecord
  has_many :user_spots, dependent: :destroy
  has_many :users, through: :user_spots
  has_many :label_spots, dependent: :destroy
  has_many :labels, through: :label_spots
  has_many :spot_trips
  has_many :trips, through: :spot_trips
  acts_as_geolocated lat: 'lat', lng: 'long'

  validates :name, presence: true
  validates :lat, presence: true
  validates :long, presence: true

  scope :ordered, -> { order(id: :desc) }

  attr_accessor :ids

  HEX_VALUES = {
    '#3B71CA' =>  "Blue",
    '#9FA6B2' =>  "Gray",
    '#14A44D' => "Green",
    '#DC4C64' => "Red",
    '#E4A11B' => "Yellow",
    '#54B4D3' => "Light Blue",
    '#FBFBFB' => "White",
    '#332D2D' => "Black"
  }

end
