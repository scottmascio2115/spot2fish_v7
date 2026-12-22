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

  # The cards a create/update/destroy stream replaces because their PB status
  # changed, other than the one the stream already renders.
  def personal_best_replacements
    @personal_bests&.changed_catches(except: @catch) || []
  end
end
