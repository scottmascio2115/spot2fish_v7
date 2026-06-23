# frozen_string_literal: true

# A user's like on a likeable feed item (Post or Spot).
class Like < ApplicationRecord
  belongs_to :user
  belongs_to :likeable, polymorphic: true

  validates :user_id, uniqueness: { scope: %i[likeable_type likeable_id] }
end
