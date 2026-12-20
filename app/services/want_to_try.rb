# frozen_string_literal: true

# "Want to try" (S2F-083): an owner's mark on a saved spot they have not
# fished yet. The mark is owner data: only the spot's owners (co-owners via
# user_spots included) ever see it, and only on the surfaces that ask for it
# (My Spots, the spot page, the form's own answers). Every read of the
# want_to_try_spots flag goes through here, so S2F-084 and S2F-085 reuse it.
module WantToTry
  FILTER = 'want_to_try'

  module_function

  def enabled?(user) = FeatureFlag.enabled?(:want_to_try_spots, user)

  # Whether `user` may see the chip on `spot`. Reads the spot's preloaded
  # users when the caller eager-loaded them (owned_by?), so a list of cards
  # costs no query per card.
  def chip?(user, spot) = enabled?(user) && spot.want_to_try? && spot.owned_by?(user)

  def filter(scope, param) = param == FILTER ? scope.where(want_to_try: true) : scope

  # S2F-084: a newly logged catch at one of the angler's own marked spots
  # takes the spot off the list. One conditional UPDATE: the ownership
  # subquery repeats catch_params' rule (defence in depth), and the
  # want_to_try condition makes two simultaneous catches report "first" only
  # once. No updated_at bump: the mark is owner-only state, not content.
  # Returns whether this catch cleared the mark.
  def clear_for_catch!(catch) # rubocop:disable Naming/PredicateMethod -- the card fixes this name: the bang says it writes, the boolean says whether it did
    return false unless catch.spot_id.present? && enabled?(catch.user)

    owned = catch.user.spots.where(id: catch.spot_id).select(:id)
    Spot.where(id: owned, want_to_try: true).update_all(want_to_try: false) == 1
  end
end
