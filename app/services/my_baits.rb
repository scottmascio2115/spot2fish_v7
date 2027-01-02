# frozen_string_literal: true

# "Your baits" (S2F-250): what each bait in an angler's own logbook has caught.
#
# Reads only `user.catches` (private and under review alike: it is the angler's
# own logbook), never another angler's, co-owners included. Baits are grouped
# by BaitTally's key. Two queries at most, whatever the number of catches: one
# pluck of the catch columns, aggregated in Ruby, and one for the species
# names. No spot is loaded: a bait's spots are only counted.
class MyBaits
  SHOWN = 50
  TOP_SPECIES = 3
  TOP_MONTHS = 2
  # A bait claims best months from this many catches, and only months with at
  # least MONTH_MIN of them: one fish in May is not a pattern.
  READY_AT = 3
  MONTH_MIN = 2
  # How often an angler's "opened" marker may be rewritten (S2F-251).
  SEEN_THROTTLE = 1.hour
  COLUMNS = %i[id fish_id spot_id bait_used caught_at caught_at_zone length weight].freeze

  Row = Struct.new(*COLUMNS) do
    # As Catch#local_caught_at.
    def local_caught_at = CatchTime.local(caught_at, caught_at_zone)
  end

  # One bait. top_species: [[name, count], ...]; best_months: month numbers;
  # biggest: a Biggest, or nil when no catch has a length or weight.
  Bait = Data.define(:label, :catch_count, :spot_count, :species_count, :top_species, :best_months, :biggest)
  Biggest = Data.define(:id, :name, :length, :weight)

  # Records that `user` opened the page, for the admin My baits panel (S2F-251):
  # users.my_baits_seen_at, written at most once per SEEN_THROTTLE and without
  # bumping updated_at. Only MyBaitsController#show calls it, once the page is
  # going to render.
  def self.mark_shown!(user, now: Time.current)
    seen_at = user.my_baits_seen_at
    return if seen_at && seen_at > now - SEEN_THROTTLE

    user.update_column(:my_baits_seen_at, now)
  end

  def initialize(user)
    @user = user
  end

  # How many baits the logbook has, shown or not.
  def total = groups.size

  def any? = total.positive?

  # The SHOWN baits with the most catches, ties by the folded text.
  def rows
    @rows ||= shown.map { |key, catches| bait(key, catches) }
  end

  private

  def groups
    @groups ||= @user.catches.where.not(bait_used: nil).pluck(*COLUMNS)
                     .map { |values| Row.new(*values) }
                     .group_by { |row| BaitTally.fold(row.bait_used) }
                     .except(nil)
  end

  def shown
    @shown ||= groups.sort_by { |key, catches| [-catches.size, key] }.first(SHOWN)
  end

  def bait(key, catches)
    species = species_of(catches)
    Bait.new(label: BaitTally.label(key), catch_count: catches.size,
             spot_count: catches.filter_map(&:spot_id).uniq.size,
             species_count: species.size, top_species: species.first(TOP_SPECIES),
             best_months: best_months(catches), biggest: biggest(catches))
  end

  # [[name, count], ...], most caught first, ties by name whatever its capitals.
  def species_of(catches)
    catches.map(&:fish_id).tally
           .map { |fish_id, size| [species_names[fish_id], size] }
           .sort_by { |name, size| [-size, name.downcase] }
  end

  # Over all years together, each catch in the month its logbook card shows.
  def best_months(catches)
    return [] if catches.size < READY_AT

    catches.map { |row| row.local_caught_at.month }.tally
           .select { |_, size| size >= MONTH_MIN }
           .sort_by { |month, size| [-size, month] }
           .first(TOP_MONTHS)
           .map(&:first)
  end

  # All species together, by the app's one ranking rule.
  def biggest(catches)
    PersonalBests.best_of(catches)&.then do |row|
      Biggest.new(id: row.id, name: species_names[row.fish_id], length: row.length, weight: row.weight)
    end
  end

  def species_names
    @species_names ||= Fish.where(id: shown.flat_map { |_, catches| catches.map(&:fish_id) }.uniq)
                           .pluck(:id, :name).to_h
  end
end
