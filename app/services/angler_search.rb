# frozen_string_literal: true

# Fuzzy name search for the Anglers directory. Filters a pre-loaded array of
# users down to those whose displayed name fuzzily matches a query, ordered
# best-match first. Tolerance grows looser as the score drops:
#   exact match > prefix > substring > subsequence ("jhn" -> "john").
# Anglers whose name doesn't even contain the query as a subsequence are dropped.
module AnglerSearch
  module_function

  # users: Array<User>, query: String. Returns Array<User> best-match first.
  # A blank query returns the list unchanged (caller decides default ordering).
  def call(users, query)
    needle = normalize(query)
    return users if needle.blank?

    users.filter_map { |user| (points = score(user, needle)) && [user, points] }
         .sort_by { |(user, points)| [-points, normalize(user.name)] }
         .map(&:first)
  end

  # Higher is a better match; nil means no match at all.
  def score(user, needle)
    name = normalize(user.name)
    return if name.blank?

    if name == needle then 4
    elsif name.start_with?(needle) then 3
    elsif name.include?(needle) then 2
    elsif subsequence?(name, needle) then 1
    end
  end

  def normalize(str)
    str.to_s.downcase.strip
  end

  # True when every character of `needle` appears in `haystack` in order, gaps
  # allowed — cheap typo/abbreviation tolerance without a Levenshtein pass.
  def subsequence?(haystack, needle)
    i = 0
    haystack.each_char do |char|
      i += 1 if char == needle[i]
      return true if i == needle.length
    end
    needle.empty?
  end
end
