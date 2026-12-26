# frozen_string_literal: true

# The UUID of a catch the angler deleted, or undid before it arrived (S2F-205):
# a phone that sends it again is told it is saved, and nothing is logged.
# Written and read through ClientCatch. It holds nothing about the catch
# itself, and the foreign key removes it with its angler.
class DeletedCatchUuid < ApplicationRecord
  # A day longer than a phone may send a catch that waited: after that the
  # catch is refused as too old. Pruned daily (config/recurring.yml).
  KEEP_FOR = ClientCatch::MAX_AGE + 1.day

  belongs_to :user

  def self.prune!(older_than: KEEP_FOR.ago)
    where(deleted_at: ...older_than).delete_all
  end
end
