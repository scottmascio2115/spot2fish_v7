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

  # Material Design 500-series palette. Keys are stored in spots.color, so
  # they must not change; hex values are resolved at render time.
  HEX_VALUES = {
    Blue: '#2196F3',
    Gray: '#9E9E9E',
    Green: '#4CAF50',
    Red: '#F44336',
    Yellow: '#FFC107',
    'Light Blue': '#03A9F4',
    Light: '#F5F5F5',
    Dark: '#263238'
  }.freeze

  # Colors too light to carry white text (used to pick a readable on-color)
  LIGHT_COLORS = %i[Yellow Light].freeze
end
