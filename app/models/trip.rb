# frozen_string_literal: true

class Trip < ApplicationRecord
  has_many :trip_users
  has_many :users, through: :trip_users
  has_many :spot_trips
  has_many :spots, through: :spot_trips
  has_many :trip_emails
end
