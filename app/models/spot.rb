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
    "Blue": '#3B71CA',
    "Gray": '#9FA6B2',
    "Green": '#14A44D',
    "Red": '#DC4C64',
    "Yellow": '#E4A11B',
    "Light Blue": '#54B4D3',
    "Light": '#dedde0',
    "Dark": '#050031'
  };
end
