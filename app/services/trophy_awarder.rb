# frozen_string_literal: true

# Recomputes the length and weight trophies for a single species from scratch.
# It is deliberately idempotent: it derives the rightful holder of each category
# purely from the current set of catches, so running it once or ten times yields
# the same Trophy rows. Wired to Catch's after_commit hooks, it re-awards on
# every catch create/update/destroy.
#
# Eligibility (DESIGN DECISION 2): a catch competes for the LENGTH trophy only if
# it has BOTH a photo AND a non-null length; for WEIGHT, a photo AND a non-null
# weight. No photo => no trophy.
#
# A catch whose trophy an admin removed (`trophy_revoked_at`, see
# Trophy#revoke!) never competes again, so a moderation removal sticks.
#
# Visibility: only PUBLIC catches compete. Catches are private by default and a
# trophy card shows the catch's photo, angler and measurement to everyone, so a
# private catch must never hold one. Because every catch save re-runs the
# awarder, flipping `public` off hands the trophy to the next eligible public
# catch (or removes it) in the same transaction, and flipping it on makes the
# catch compete.
#
# Tiebreak (DESIGN DECISION 4): greatest value wins; ties go to the earliest
# created_at (then lowest id) so the holder is fully deterministic.
class TrophyAwarder
  # Re-award both categories for the species the given catch belongs to. Accepts
  # a Catch or a raw fish_id so callbacks can re-award a species whose winning
  # catch was just destroyed.
  def self.reevaluate_for(catch_or_fish_id)
    fish_id = catch_or_fish_id.is_a?(Catch) ? catch_or_fish_id.fish_id : catch_or_fish_id
    new(fish_id).call
  end

  def initialize(fish_id)
    @fish_id = fish_id
  end

  def call
    return if @fish_id.nil?

    Trophy.categories.each_key { |category| award(category) }
  end

  private

  # Set (or clear) the holder of one category for this species. We only touch the
  # row when the winner actually changes, keeping re-runs a no-op.
  def award(category)
    winner = winning_catch(category)
    trophy = Trophy.find_or_initialize_by(fish_id: @fish_id, category: category)

    if winner.nil?
      trophy.destroy if trophy.persisted?
    elsif trophy.catch_id != winner.id
      trophy.catch = winner
      trophy.save!
    end
  end

  # The record-holding catch for a category, or nil if none is eligible.
  def winning_catch(category)
    measure = category.to_sym # :length or :weight
    Catch.where(fish_id: @fish_id)
         .trophy_eligible
         .shared_publicly
         .where.not(measure => nil)
         .joins(:photo_attachment)
         .order(measure => :desc, created_at: :asc, id: :asc)
         .first
  end
end
