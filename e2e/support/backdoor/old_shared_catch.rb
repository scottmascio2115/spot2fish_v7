# frozen_string_literal: true

# The shared catch check journey (S2F-172): an angler who joined, and shared a
# catch, before the fix for "unticking share did nothing" went live. The dates
# are fixed, never relative to today.
module E2eBackdoor
  JOINED_BEFORE_FIX = Time.utc(2026, 10, 1, 12)
  SHARED_BEFORE_FIX = Time.utc(2026, 12, 15, 12)

  module_function

  # payload: { user_id:, fish_id:, weight: }
  def old_shared_catch(payload)
    user = User.find(payload.fetch('user_id'))
    user.update_columns(created_at: JOINED_BEFORE_FIX)
    record = user.catches.create!(fish: Fish.find(payload.fetch('fish_id')), weight: payload.fetch('weight'),
                                  caught_at: SHARED_BEFORE_FIX, created_at: SHARED_BEFORE_FIX, public: true)
    { id: record.id }
  end
end
