# frozen_string_literal: true

# Whether an angler is back after a lapse and has not been welcomed for it yet
# (the welcome-back card, S2F-021). A lapse is LAPSE with no activity by
# AnglerActivity's definition (a catch logged or a spot saved; page views and
# sign-ins never count), measured from `since`: the latest activity, or the
# sign-up time for an angler who never logged anything.
#
# Once per return: `mark_seen!` records the welcome, and the angler is not
# eligible again until new activity moves `since` past it and another full
# lapse passes. Smoke-test accounts are never eligible; official accounts are
# (the founder is a real person).
#
# Reads only the user's own row and two single-user aggregates; it never reads
# or returns coordinates, spot names or catch details.
class WelcomeBack
  LAPSE = 30.days

  attr_reader :user, :now

  def initialize(user, now: Time.current)
    @user = user
    @now = now
  end

  def since
    @since ||= AnglerActivity.last_active_at(user) || user.created_at
  end

  def eligible?
    return false if user.smoke_test?
    return false if since > now - LAPSE

    seen = user.welcome_back_seen_at
    seen.nil? || seen < since
  end

  # No callbacks and no updated_at bump: being welcomed is not an edit.
  def mark_seen!
    user.update_column(:welcome_back_seen_at, now)
  end
end
