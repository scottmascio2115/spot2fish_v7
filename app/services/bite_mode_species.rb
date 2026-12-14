# frozen_string_literal: true

# The species buttons on the bite-mode screen (S2F-039): what this angler is
# most likely to land at this spot, so most fish are one tap.
#
# Order: the angler's own catch count at the spot, then their catch count
# anywhere (which also breaks a tie at the spot), then FALLBACK in its order,
# skipping species already chosen. Remaining ties break by species name. Two
# grouped counts and one Fish lookup, whatever the angler's history.
class BiteModeSpecies
  FALLBACK = ['Largemouth Bass', 'Bluegill', 'Black Crappie', 'Walleye', 'Smallmouth Bass'].freeze

  def self.for(user, spot, limit: 3)
    new(user, spot, limit).species
  end

  def initialize(user, spot, limit)
    @user = user
    @spot = spot
    @limit = limit
  end

  def species
    at_spot = counts(@user.catches.where(spot: @spot))
    overall = counts(@user.catches)
    fishes = candidates(overall.keys)

    (ranked(fishes, at_spot, overall) + ranked(fishes, overall) + fallback(fishes)).uniq.first(@limit)
  end

  private

  # { fish_id => catch count }, one grouped query.
  def counts(catches) = catches.group(:fish_id).count

  # The species the angler has caught, plus the fallback list: one query.
  def candidates(fish_ids) = Fish.where(id: fish_ids).or(Fish.where(name: FALLBACK)).to_a

  def fallback(fishes)
    FALLBACK.filter_map { |name| fishes.find { |fish| fish.name == name } }
  end

  # The species in `counts`, most caught first; `tie_break` counts settle an
  # equal count before the name does.
  def ranked(fishes, counts, tie_break = {})
    fishes.select { |fish| counts.key?(fish.id) }
          .sort_by { |fish| [-counts[fish.id], -tie_break.fetch(fish.id, 0), fish.name] }
  end
end
