# frozen_string_literal: true

class UserSpot < ActiveRecord::Base
  belongs_to :spot
  belongs_to :user
end
