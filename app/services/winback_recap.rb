# frozen_string_literal: true

# What the win-back recap (WinbackMailer) says about one member, read only
# from their own logbook: how many spots they have saved, their best catch and
# the most recent started trip they created. Four small queries per member.
#
# Spot privacy: the recap carries no coordinates, map or address. The best
# catch's spot is named only when the member owns it and it is not
# soft-deleted (a catch can sit at a spot someone else saved). A trip shows
# its name and start date only, never the other members on it.
class WinbackRecap
  # Longest, then heaviest, then most recently caught. NULLs sort last, so a
  # catch with no length never beats one with a length (plain DESC would put
  # NULLs first in Postgres).
  BEST_CATCH_ORDER = Arel.sql(
    'catches.length DESC NULLS LAST, catches.weight DESC NULLS LAST, catches.caught_at DESC NULLS LAST, catches.id DESC'
  )

  attr_reader :user, :now

  def initialize(user, now: Time.current)
    @user = user
    @now = now
  end

  def spots_count
    @spots_count ||= user.user_spots.joins(:spot).where(spots: { deleted_at: nil }).count
  end

  # Catches of any visibility: it is the member's own logbook.
  def best_catch
    return @best_catch if defined?(@best_catch)

    @best_catch = user.catches.includes(:fish, :spot).order(BEST_CATCH_ORDER).first
  end

  # "2.5 lb · 24.0 in" as the catch card writes it, leaving out a missing part.
  def measurements
    return unless best_catch

    parts = []
    parts << "#{best_catch.weight} #{Catch::WEIGHT_UNIT}" if best_catch.weight.present?
    parts << "#{best_catch.length} #{Catch::LENGTH_UNIT}" if best_catch.length.present?
    parts.join(' · ').presence
  end

  def best_catch_spot_name
    return @best_catch_spot_name if defined?(@best_catch_spot_name)

    spot = best_catch&.spot
    @best_catch_spot_name = (spot.name if spot && spot.deleted_at.nil? && spot.owned_by?(user))
  end

  # Only trips the member created: a trip another member created and invited
  # them to carries a name they did not write, so it never appears. Legacy trips
  # with no recorded creator are left out for the same reason.
  def last_trip
    return @last_trip if defined?(@last_trip)

    @last_trip = user.trips.where(creator_id: user.id, start_date: ..now).order(start_date: :desc, id: :desc).first
  end
end
