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

  after_create_commit lambda {
                        broadcast_prepend_later_to 'spots',
                                                   partial: 'spots/spot',
                                                   locals: { spot: self },
                                                   target: 'spots'
                      }

  after_update_commit lambda {
                        broadcast_replace_later_to 'spots',
                                                   partial: 'spots/spot',
                                                   locals: { spot: self },
                                                   target: "spot_#{id}"
                      }

  after_destroy_commit lambda {
                         broadcast_remove_to 'spots',
                                             target: "spot_#{id}"
                       }
end
