class Spot < ApplicationRecord
  validates :name, presence: true

  scope :ordered, -> { order(id: :desc) }

  after_create_commit -> { broadcast_prepend_to "spots",
                           partial: "spots/spot",
                           locals: { spot: self },
                           target: "spots" }
end
