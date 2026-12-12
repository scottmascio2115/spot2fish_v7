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
# Moderation: a catch with a pending report (a member's, or the one
# ModeratePhotoJob files for a flagged photo) is hidden everywhere until an
# admin reviews it, so it does not compete either. Report re-runs the awarder
# whenever a catch's reports change: the next eligible catch holds the trophy
# during the review, and the catch competes again once it is cleared. A catch
# the admin deletes is gone; one whose trophy the admin revoked stays out.
#
# When no other catch can take the record, the trophy row is left where it is
# for the length of the review instead of being deleted ("parked"): it is
# shown to nobody (Trophy.visible excludes a catch under review), and its
# likes and comments are still there when the review clears. Otherwise any
# member could wipe them by reporting the catch.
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

  # The catch the trophy row of one category belongs with right now: the
  # winner, else the current holder if it is only parked for a review, else
  # nobody. `rake trophies:reevaluate_private` reads it to list the rows a run
  # would change.
  def rightful_holder(category)
    winning_catch(category) || parked_holder(category)
  end

  private

  # Set (or clear) the holder of one category for this species. We only touch the
  # row when the holder actually changes, keeping re-runs a no-op.
  def award(category)
    holder = rightful_holder(category)
    trophy = Trophy.find_or_initialize_by(fish_id: @fish_id, category: category)

    if holder.nil?
      trophy.destroy if trophy.persisted?
    elsif trophy.catch_id != holder.id
      trophy.catch = holder
      trophy.save!
    end
  end

  # The record-holding catch for a category, or nil if none is eligible.
  def winning_catch(category)
    contenders(category, Catch.can_hold_trophy)
      .order(category.to_sym => :desc, created_at: :asc, id: :asc)
      .first
  end

  # The current holder, when the only thing keeping it from the trophy is a
  # pending review (it is still public, not revoked, measured and has its
  # photo).
  def parked_holder(category)
    held = Trophy.where(fish_id: @fish_id, category: category).select(:catch_id)
    contenders(category, Catch.trophy_eligible.shared_publicly).find_by(id: held)
  end

  # Catches of this species within `scope` that have the category's
  # measurement (:length or :weight) and a photo.
  def contenders(category, scope)
    scope.where(fish_id: @fish_id)
         .where.not(category.to_sym => nil)
         .joins(:photo_attachment)
  end
end
