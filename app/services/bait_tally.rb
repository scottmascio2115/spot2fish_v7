# frozen_string_literal: true

# Counts an angler's baits as they typed them (S2F-240): case and spacing
# folded, blanks ignored, most used first, ties by the folded text; shown with
# the first letter capitalised. The one place the rule lives: SpotPatterns and
# SeasonReview both list its top, and MyBaits groups catches by its key.
module BaitTally
  module_function

  # [[bait, count], ...], at most `limit` of them.
  def top(baits, limit)
    baits.filter_map { |bait| fold(bait) }
         .tally
         .sort_by { |key, size| [-size, key] }
         .first(limit)
         .map { |key, size| [label(key), size] }
  end

  # The key two spellings of one bait share, nil for a blank. Nothing but
  # capitals and spacing is folded.
  def fold(bait) = bait.to_s.squish.downcase.presence

  # How a key is shown.
  def label(key) = key.upcase_first
end
