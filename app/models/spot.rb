# frozen_string_literal: true

class Spot < ApplicationRecord
  has_many :user_spots, dependent: :destroy
  has_many :users, through: :user_spots
  has_and_belongs_to_many :labels
  acts_as_geolocated lat: 'lat', lng: 'long'

  validates :name, presence: true
  validates :lat, presence: true
  validates :long, presence: true

  scope :ordered, -> { order(id: :desc) }
end
