# frozen_string_literal: true

# Whether an angler is back after a lapse and has not been welcomed for it yet
# (the welcome-back card, S2F-021). A lapse is LAPSE with no activity by
# AnglerActivity's definition (a catch logged, a spot saved or a bite report
# posted; page views and sign-ins never count), measured from `since`: the
# latest activity, or the sign-up time for an angler who never logged anything.
#
# Once per return: `mark_seen!` records the welcome, and the angler is not
# eligible again until new activity moves `since` past it and another full
# lapse passes. Smoke-test accounts are never eligible; official accounts are
# (the founder is a real person).
#
# The crew counts say what the angler's crew logged while they were away:
# public, unreported catches and publicly listed spots (Spot.publicly_listed:
# public, unreported, not soft-deleted, not smoke-test-owned) saved strictly after
# `since` and up to `now`. The crew is the real anglers they follow: official
# house accounts (which every new angler auto-follows, the founder included),
# smoke-test accounts (whose content the feed never shows) and anyone with a
# block either way are left out.
#
# Reads only the user's own row, single-user aggregates and counts; it never
# reads or returns coordinates, spot names, catch details or angler names.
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

  def crew_catch_count
    @crew_catch_count ||= if crew_ids.empty?
                            0
                          else
                            Catch.where(user_id: crew_ids).shared_publicly.not_under_review
                                 .where('catches.created_at > ? AND catches.created_at <= ?', since, now)
                                 .count
                          end
  end

  def crew_spot_count
    @crew_spot_count ||= if crew_ids.empty?
                           0
                         else
                           Spot.publicly_listed
                               .joins(:user_spots).where(user_spots: { user_id: crew_ids })
                               .where('user_spots.created_at > ? AND user_spots.created_at <= ?', since, now)
                               .distinct.count(:id)
                         end
  end

  private

  def crew_ids
    @crew_ids ||= user.following.real.where(official: false).ids - user.blocked_either_way_ids
  end
end
