# frozen_string_literal: true

class Spot < ApplicationRecord
  validates :name, presence: true

  scope :ordered, -> { order(id: :desc) }

  after_create_commit lambda {
                        broadcast_prepend_to 'spots',
                                             partial: 'spots/spot',
                                             locals: { spot: self },
                                             target: 'spots'
                      }
end
