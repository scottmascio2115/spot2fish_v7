# frozen_string_literal: true

# "What works here" (S2F-060): what an angler's own catches at one spot say
# about it: top species, top baits, best months, personal best and last catch.
# The personal best ranks with PersonalBests' mixed-measures rule over all the
# angler's catches at the spot, so "Personal best here" changes with it.
#
# Reads only `user.catches` at the spot (private and public alike), never
# another angler's, co-owners included. Two queries at most, whatever the
# number of catches: one pluck of the catch columns, aggregated in Ruby, and
# one for the species names. Everything is memoised, so the view can ask for
# each line without asking the database again.
class SpotPatterns
  READY_AT = 3
  TOP = 3
  TOP_MONTHS = 2
  COLUMNS = %i[id fish_id bait_used caught_at length weight caught_at_zone].freeze
  # How often an angler's "shown" marker may be rewritten (S2F-062).
  SEEN_THROTTLE = 1.hour

  Row = Struct.new(*COLUMNS) do
    # As Catch#local_caught_at.
    def local_caught_at = CatchTime.local(caught_at, caught_at_zone)
  end

  # Whether the panel (or its empty state) is on this spot page for this
  # viewer: an owner or co-owner with spot_patterns on. The one place the rule
  # lives, so what spots/show renders and what mark_shown! records agree.
  def self.visible_to?(user, spot)
    spot.owned_by?(user) && FeatureFlag.enabled?(:spot_patterns, user)
  end

  # Records that `user` was shown the panel, for the admin What works here
  # panel (S2F-062): users.spot_patterns_seen_at, written at most once per
  # SEEN_THROTTLE and without bumping updated_at. Nothing for anyone the panel
  # is not visible to.
  def self.mark_shown!(user, spot, now: Time.current)
    return unless visible_to?(user, spot)

    seen_at = user.spot_patterns_seen_at
    return if seen_at && seen_at > now - SEEN_THROTTLE

    user.update_column(:spot_patterns_seen_at, now)
  end

  def initialize(user, spot)
    @user = user
    @spot = spot
  end

  def count = rows.size

  def ready? = count >= READY_AT

  # [[species name, count], ...], most caught first, ties by name.
  def top_species
    @top_species ||= rows.group_by(&:fish_id)
                         .map { |fish_id, caught| [species_name(fish_id), caught.size] }
                         .sort_by { |name, size| [-size, name.to_s] }
                         .first(TOP)
  end

  # [[bait, count], ...]: case and spacing folded, blanks ignored, most used
  # first, ties by the folded text; shown with its first letter capitalised.
  def top_baits
    @top_baits ||= rows.filter_map { |row| row.bait_used.to_s.squish.downcase.presence }
                       .tally
                       .sort_by { |bait, size| [-size, bait] }
                       .first(TOP)
                       .map { |bait, size| [bait.upcase_first, size] }
  end

  # Month numbers (1..12) where the fish were caught, most catches first, ties in calendar order.
  def best_months
    @best_months ||= rows.map { |row| row.local_caught_at.month }
                         .tally
                         .sort_by { |month, size| [-size, month] }
                         .first(TOP_MONTHS)
                         .map(&:first)
  end

  # The best measured catch here by the personal bests ranking
  # (PersonalBests.best_of, S2F-154's mixed-measures rule over the angler's
  # catches at the spot): the heaviest when one of them has a weight and no
  # length, else the longest; nil without a measured catch. Built from the
  # plucked values, never re-loaded; name its species with #species_name.
  def personal_best
    return @personal_best if defined?(@personal_best)

    @personal_best = PersonalBests.best_of(rows)&.then { |row| Catch.new(row.to_h).tap(&:readonly!) }
  end

  # The measure "Personal best here" names, the one that ranked: :weight when
  # the spot ranks by weight or the best has no length, else :length; nil
  # without a personal best. The view reads it rather than re-deriving the rule.
  def personal_best_measure
    best = personal_best
    return unless best

    best.length && !PersonalBests.by_weight?(rows) ? :length : :weight
  end

  def last_caught_at = last_row&.local_caught_at

  # Whether that is today where the last catch was.
  def last_caught_today? = last_caught_at.present? && last_caught_at.to_date == last_caught_at.time_zone.today

  def species_name(fish_id) = species_names[fish_id]

  private

  def rows
    @rows ||= @user.catches.where(spot_id: @spot.id).pluck(*COLUMNS).map { |values| Row.new(*values) }
  end

  def last_row = rows.max_by(&:caught_at)

  def species_names
    @species_names ||= Fish.where(id: rows.map(&:fish_id).uniq).pluck(:id, :name).to_h
  end
end
