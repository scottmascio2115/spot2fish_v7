# frozen_string_literal: true

# A user's like on a likeable feed item (Post or Spot).
class Like < ApplicationRecord
  belongs_to :user
  belongs_to :likeable, polymorphic: true

  validates :user_id, uniqueness: { scope: %i[likeable_type likeable_id] }

  # THROWAWAY (proof that the diff gates fail): untested on purpose, removed in the next commit.
  def throwaway_own? = user_id == likeable.try(:user_id)

  def throwaway_label
    return 'own' if throwaway_own?

    likeable_type.downcase
  end
end
