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

  after_update_commit lambda {
                        broadcast_replace_to 'spots',
                                             partial: 'spots/spot',
                                             locals: { spot: self },
                                             target: "spot_#{self.id}"
                      }

  after_destroy_commit lambda {
                        broadcast_remove_to 'spots',
                                             target: "spot_#{self.id}"
                      }
end
