# frozen_string_literal: true

# A user-authored comment on a commentable (Post or Spot). Comments are likeable
# (polymorphic Like) and surface in popularity order under their parent. Like
# posts/spots/catches, a comment is hidden from the feed the moment it's
# reported, until an admin reviews it (see Reportable).
class Comment < ApplicationRecord
  include Reportable

  belongs_to :commentable, polymorphic: true
  belongs_to :user
  has_many :likes, as: :likeable, dependent: :destroy

  validates :body, presence: true, length: { maximum: 1000 }

  # Most-liked first; ties broken by newest so a fresh comment surfaces at the
  # top of its engagement tier (likes carry no counter cache, so count inline).
  scope :most_liked, lambda {
    left_joins(:likes)
      .group(:id)
      .order(Arel.sql('COUNT(likes.id) DESC'), created_at: :desc)
  }
end
