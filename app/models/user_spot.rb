# frozen_string_literal: true

class UserSpot < ActiveRecord::Base
  # Subquery of the spots any of these anglers owns. The platform-wide spot
  # listings use it to leave out the spots of anglers the viewer has a block
  # with: `Spot.where.not(id: UserSpot.spot_ids_of(ids))`.
  def self.spot_ids_of(user_ids)
    where(user_id: user_ids).select(:spot_id)
  end

  belongs_to :spot
  belongs_to :user
end
