# frozen_string_literal: true

# One bite-mode session (S2F-039): the catches an angler logged at one of
# their spots since `since`. There is no session table; `since` is epoch
# seconds that the bite page carries on every form, clamped by `.since`.
class BiteModeSession
  MAX_AGE = 24.hours
  DOUBLE_TAP = 3.seconds
  # A bait counts as "today's" for this long (S2F-041). The app runs in UTC
  # and users have no time zone, so a calendar day would split an evening.
  BAIT_WINDOW = 12.hours

  # A `since` param as a time: an epoch inside the last 24 hours, else
  # `fallback` (missing, unparseable, in the future or too old).
  def self.since(raw, fallback:)
    seconds = Integer(raw.to_s, 10, exception: false)
    return fallback if seconds.nil?

    time = Time.zone.at(seconds)
    now = Time.current
    time.between?(now - MAX_AGE, now) ? time : fallback
  end

  # { spot_id => bait } for the given spots: the newest own bait at each (by
  # caught_at, then id) that is recent, i.e. caught in the last BAIT_WINDOW or
  # logged since `since`. One query; only the user's own catches, so another
  # angler's bait at a shared, co-owned or public spot is never used. Also
  # read by the catch form (SmartCatchDefaults, S2F-100).
  def self.recent_baits(user, spot_ids, since:)
    user.catches.where(spot_id: spot_ids).where.not(bait_used: [nil, ''])
        .where('catches.caught_at >= ? OR catches.created_at >= ?', BAIT_WINDOW.ago, since)
        .order(:spot_id, caught_at: :desc, id: :desc)
        .pluck(Arel.sql('DISTINCT ON (catches.spot_id) catches.spot_id'), :bait_used).to_h
  end

  def initialize(user, spot, since)
    @user = user
    @spot = spot
    @since = since
  end

  # [[species name, count], ...], most first, then by name. One query.
  def tally
    @tally ||= session_catches.joins(:fish).group('fishes.name').count.sort_by { |name, count| [-count, name] }
  end

  def summary
    return 'No fish yet this session' if tally.empty?

    "#{listed(tally)} this session"
  end

  # The summary for a place with `room` characters (S2F-201): all of it when it
  # fits, else the total, as many species as fit and how many fish that leaves
  # out, so the numbers always add up: "9 fish: 4 Bluegill, 2 Walleye, +3 more".
  def short_summary(room)
    return summary if tally.empty? || summary.length <= room

    (tally.size - 1).downto(1).map { |shown| total_and_first(shown) }.find { |text| text.length <= room } ||
      "#{fish_count(tally)} fish this session"
  end

  # The bait on the newest catch (by caught_at, then id) at this spot that
  # had one and is recent: caught in the last BAIT_WINDOW or logged during
  # this session. An older bait is never copied (S2F-041).
  def last_bait
    self.class.recent_baits(@user, [@spot.id], since: @since)[@spot.id]
  end

  # A second log of the same species at this spot within 3 seconds is a
  # double tap, not a second fish.
  def duplicate?(fish)
    spot_catches.where(fish: fish).exists?(['catches.created_at > ?', DOUBLE_TAP.ago])
  end

  def last_catch
    session_catches.order(created_at: :desc, id: :desc).first
  end

  private

  def listed(counts) = counts.map { |name, count| "#{count} #{name}" }.join(', ')

  def fish_count(counts) = counts.sum(&:last)

  def total_and_first(shown)
    first = tally.first(shown)
    "#{fish_count(tally)} fish: #{listed(first)}, +#{fish_count(tally) - fish_count(first)} more"
  end

  def spot_catches
    @user.catches.where(spot: @spot)
  end

  def session_catches
    spot_catches.where(created_at: @since..)
  end
end
