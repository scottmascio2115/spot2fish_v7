# frozen_string_literal: true

class LabelSpot < ActiveRecord::Base
  belongs_to :spot
  belongs_to :label
end
