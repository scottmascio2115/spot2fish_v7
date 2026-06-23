# frozen_string_literal: true

# Grants a specific `user` access to a `shared` spot. Created/destroyed via the
# spot owner's `shared_user_ids` selection in the spot form.
class SpotShare < ApplicationRecord
  belongs_to :spot
  belongs_to :user

  validates :spot_id, uniqueness: { scope: :user_id }
end
