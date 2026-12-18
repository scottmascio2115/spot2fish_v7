# frozen_string_literal: true

# The smart catch form journey's second spot (S2F-100): an own catch there
# with its own recent bait, logged before the journey reopens the form.
module E2eBackdoor
  module_function

  # payload: { user_id:, spot_id:, fish_id:, bait:, minutes_ago: } -- a private
  # catch at one of the angler's own spots, caught minutes_ago.
  def recent_catch(payload)
    user = User.find(payload.fetch('user_id'))
    at = payload.fetch('minutes_ago').to_i.minutes.ago
    record = user.catches.create!(spot: user.spots.find(payload.fetch('spot_id')),
                                  fish: Fish.find(payload.fetch('fish_id')),
                                  bait_used: payload.fetch('bait'), caught_at: at, created_at: at, public: false)
    { id: record.id }
  end
end
