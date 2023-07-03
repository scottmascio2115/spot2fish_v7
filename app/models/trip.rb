# frozen_string_literal: true

class Trip < ApplicationRecord
  has_many :user_trips
  has_many :users, through: :user_trips
  has_many :trip_spots
  has_many :spots, through: :trip_spots
  has_many :trip_emails
end
