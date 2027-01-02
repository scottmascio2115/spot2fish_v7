# frozen_string_literal: true

# Catch card helpers.
module CatchesHelper
  # Whether the catch card shows the PB chip (S2F-150). Reads only the
  # @personal_bests the page set (logbook, own catch page, the save streams);
  # never looks a PB up itself, so the shared card costs no query in the feed
  # or on a profile and shows no chip there.
  def personal_best_chip?(record)
    @personal_bests&.pb?(record) || false
  end

  # Whether the catch card shows the Share button (S2F-162), and with it the
  # line about a photo the link does not show yet. Like the PB chip: only what
  # the page set (CatchCards#offer_share), never a lookup.
  def share_button?(record) = @shareable_ids&.include?(record.id) || false

  def share_photo_pending?(record) = @share_photo_pending_ids&.include?(record.id) || false

  # The year the logbook's season link opens (S2F-240), or nil for no link: the
  # flag off, no catch on the page, or a paged frame, which keeps only itself.
  def season_link_year(catches)
    return if turbo_frame_request? || catches.none? || !FeatureFlag.enabled?(:season_review, current_user)

    SeasonReview.linked_year(current_user)
  end

  # Whether the logbook links to "Your baits" (S2F-250), by the season link's
  # rules. It does not ask whether any catch has a bait: the page says where to
  # add one.
  def my_baits_link?(catches)
    !turbo_frame_request? && catches.any? && FeatureFlag.enabled?(:my_baits, current_user)
  end

  # The cards a create/update/destroy stream replaces because their PB status
  # changed, other than the one the stream already renders.
  def personal_best_replacements
    @personal_bests&.changed_catches(except: @catch) || []
  end
end
