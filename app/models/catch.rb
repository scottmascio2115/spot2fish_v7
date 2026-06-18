# frozen_string_literal: true

# A logged catch: the fish an angler landed at one of their spots, with optional
# measurements, bait, conditions, notes and a photo. Catches are private by
# default; marking one `public` surfaces it in the feed (where it can be liked
# and, via Reportable, flagged and auto-hidden like posts and spots).
class Catch < ApplicationRecord
  include Reportable

  belongs_to :user
  belongs_to :spot
  belongs_to :fish

  has_one_attached :photo
  has_many :likes, as: :likeable, dependent: :destroy

  validates :caught_at, presence: true
  validates :weight, numericality: { greater_than: 0 }, allow_nil: true
  validates :length, numericality: { greater_than: 0 }, allow_nil: true

  scope :ordered, -> { order(caught_at: :desc) }
  scope :shared_publicly, -> { where(public: true) }

  # Catches `user` is allowed to see: their own, plus anyone's public catches.
  scope :visible_to, lambda { |user|
    where('catches.public = TRUE OR catches.user_id = :uid', uid: user&.id)
  }

  def viewable_by?(user)
    public? || (user.present? && user_id == user.id)
  end
end
