# frozen_string_literal: true

class Label < ApplicationRecord
  belongs_to :user
  has_many :label_spots, dependent: :destroy
  has_many :spots, through: :label_spots
  validates :name, presence: true
end
