# frozen_string_literal: true

class Label < ApplicationRecord
  belongs_to :user
  has_and_belongs_to_many :spots
  validates :name, presence: true
end
