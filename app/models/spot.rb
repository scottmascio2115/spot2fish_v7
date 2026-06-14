# frozen_string_literal: true

class Spot < ApplicationRecord
  has_many :user_spots, dependent: :destroy
  has_many :users, through: :user_spots
  has_many :spot_trips
  has_many :trips, through: :spot_trips
  acts_as_geolocated lat: 'lat', lng: 'long'

  validates :name, presence: true
  validates :lat, presence: true
  validates :long, presence: true

  scope :ordered, -> { order(id: :desc) } # newest first (default)
  scope :oldest_first, -> { order(id: :asc) }
  scope :search_by_name, lambda { |query|
    query.present? ? where('name ILIKE ?', "%#{sanitize_sql_like(query)}%") : all
  }

  def self.sorted(direction)
    direction == 'oldest' ? oldest_first : ordered
  end
end
