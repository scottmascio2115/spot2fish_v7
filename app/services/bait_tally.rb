# frozen_string_literal: true

# Counts an angler's baits as they typed them (S2F-240): case and spacing
# folded, blanks ignored, most used first, ties by the folded text; shown with
# the first letter capitalised. The one place the rule lives: SpotPatterns and
# SeasonReview both list its top.
module BaitTally
  module_function

  # [[bait, count], ...], at most `limit` of them.
  def top(baits, limit)
    baits.filter_map { |bait| bait.to_s.squish.downcase.presence }
         .tally
         .sort_by { |bait, size| [-size, bait] }
         .first(limit)
         .map { |bait, size| [bait.upcase_first, size] }
  end
end
