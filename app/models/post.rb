# frozen_string_literal: true

# A user-authored feed post: free-form fishing content with an optional photo.
class Post < ApplicationRecord
  belongs_to :user
  has_one_attached :photo
  has_many :likes, as: :likeable, dependent: :destroy
  has_many :reports, as: :reportable, dependent: :destroy

  validate :body_or_photo_present

  scope :ordered, -> { order(created_at: :desc) }

  private

  def body_or_photo_present
    return if body.present? || photo.attached?

    errors.add(:base, 'Post must have text or a photo')
  end
end
