# frozen_string_literal: true

class UserSpot < ApplicationRecord
  belongs_to :spot
  belongs_to :user
end
