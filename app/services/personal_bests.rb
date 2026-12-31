# frozen_string_literal: true

# Personal bests (S2F-150): an angler's best measured catch of each species.
#
# The ranking rule, the one place it lives: among one angler's catches of one
# species that have a length or a weight (private, public and under review
# alike: the record is the angler's own), one measure ranks, decided per
# (angler, species) group (S2F-154, the mixed-measures rule):
#
# - By weight when the group has at least one catch with a weight and no
#   length: heaviest first; equal weights go to the longer (no length ranks
#   below any length); then the newer caught_at, then the higher id. A
#   length-only catch ranks below every weighed catch, longest first among
#   themselves, so it never takes the chip from (or announces over) a catch
#   it cannot be compared with.
# - By length otherwise (every measured catch has a length): longest first;
#   equal lengths go to the heavier (no weight ranks below any weight); then
#   newer, then higher id.
#
# Accepted consequence: logging the first weight-only catch of a species can
# move the chip from the longest catch to the heaviest weighed one without a
# notice line, and deleting or measuring the last weight-only catch moves it
# back the same way. With a 2 lb weight-only, a 20 in / 4 lb and a 25 in
# length-only catch, the chip is on the 20 in / 4 lb catch, not the longer
# 25 in one: by weight, length-only catches rank last.
#
# The winner is a PB only once the angler has MIN_MEASURED such catches of
# the species.
#
# To a viewer who is not the catch's owner (S2F-152), only the owner's public,
# not-under-review measured catches rank, for the winner, the count and the
# ranking measure alike: the chip then tells others nothing the public cards
# do not already show.
#
# Computed at render time, never stored. ORDER_SQL is the rule in SQL and
# .best_of its Ruby twin (SpotPatterns ranks with it); S2F-151/152 build on
# this interface.
class PersonalBests
  # Reads `catches.by_weight`, the group's ranking measure, computed by
  # .winners in a subquery aliased `catches`.
  ORDER_SQL = 'CASE WHEN catches.by_weight THEN catches.weight END DESC NULLS LAST, ' \
              'catches.length DESC NULLS LAST, catches.weight DESC NULLS LAST, ' \
              'catches.caught_at DESC, catches.id DESC'
  BY_WEIGHT_SQL = 'BOOL_OR(catches.length IS NULL AND catches.weight IS NOT NULL)'
  MEASURED_SQL = 'catches.length IS NOT NULL OR catches.weight IS NOT NULL'
  MIN_MEASURED = 2

  # Which of a page's catches are PBs: answers #pb? without asking again.
  Result = Struct.new(:ids) do
    def pb?(record) = ids.include?(record.id)
  end

  # The ranking winner among `rows` (anything answering id, length, weight
  # and caught_at), the Ruby twin of ORDER_SQL: the ranking measure is decided
  # from `rows`, then the best measured row wins; nil without one.
  def self.best_of(rows)
    measured = rows.select { |row| row.length || row.weight }
    by_weight = by_weight?(measured)
    measured.max_by { |row| sort_key(row, by_weight:) }
  end

  # Whether `rows` rank by weight: one of them has a weight and no length.
  def self.by_weight?(rows) = rows.any? { |row| row.length.nil? && row.weight }

  # ORDER_SQL as a Ruby key. A stored length or weight is always > 0, so
  # counting a missing one as 0 matches NULLS LAST.
  def self.sort_key(row, by_weight:)
    [(by_weight ? row.weight || 0 : 0), row.length || 0, row.weight || 0, row.caught_at, row.id]
  end
  private_class_method :sort_key

  def self.enabled?(user) = FeatureFlag.enabled?(:personal_bests, user)

  # For the owner's own pages (logbook): the PBs among the viewer's own
  # catches in `catches`, or nil with personal_bests off for the viewer (no
  # chip). Another angler's catches never get one here.
  def self.for_owner(viewer, catches)
    for_catches(catches.select { |record| record.user_id == viewer.id }, viewer: viewer) if enabled?(viewer)
  end

  # For pages others see too (feed, profile timeline, catch page, S2F-152):
  # the PBs among `catches` as `viewer` may know them, or nil with
  # personal_bests off for the viewer (no chip, no query).
  def self.for_viewer(viewer, catches)
    for_catches(catches, viewer: viewer) if enabled?(viewer)
  end

  # The PBs among `catches` (any anglers, any species), in one query. The
  # viewer's own catches rank in full; anyone else's on what `viewer` may see.
  def self.for_catches(catches, viewer:)
    pairs = catches.map { |record| [record.user_id, record.fish_id] }.uniq
    return Result.new(Set.new) if pairs.empty?

    ranked = winners(measured_for(viewer).where(pairs_sql(pairs)))
    Result.new(ranked.where('ranked.measured >= ?', MIN_MEASURED).pluck('ranked.id').to_set)
  end

  # The measured catches that rank for `viewer`: their own, and everyone's
  # public catches not under review.
  def self.measured_for(viewer)
    Catch.where(MEASURED_SQL).merge(Catch.where(user_id: viewer&.id).or(Catch.shared_publicly.not_under_review))
  end
  private_class_method :measured_for

  def self.pairs_sql(pairs)
    tuples = (['(?, ?)'] * pairs.size).join(', ')
    Catch.sanitize_sql_array(["(catches.user_id, catches.fish_id) IN (#{tuples})", *pairs.flatten])
  end
  private_class_method :pairs_sql

  # The winner of each (angler, species) in `scope`, with its count of
  # measured catches as `measured` and its group's ranking measure as
  # `by_weight`: a FROM (subquery) AS ranked relation, one query. The measure
  # is decided over `scope`, the same rows the winner is ranked in.
  def self.winners(scope)
    partition = 'PARTITION BY catches.user_id, catches.fish_id'
    measured = scope.select("catches.*, #{BY_WEIGHT_SQL} OVER (#{partition}) AS by_weight")
    ranked = Catch.from(measured, :catches)
                  .select("catches.*, ROW_NUMBER() OVER (#{partition} ORDER BY #{ORDER_SQL}) AS rank, " \
                          "COUNT(*) OVER (#{partition}) AS measured")
    Catch.from(ranked, :ranked).select('ranked.*').where('ranked.rank = 1')
  end

  # The notice line for `record`, the ranking winner after its save, when
  # `previous_best` was the winner before it; nil without one. `by_weight` is
  # the after-ranking's measure (PersonalBests::Announcement has the rules).
  def self.announcement_for(record, previous_best:, by_weight:)
    Announcement.new(record, previous_best, by_weight:).line if previous_best
  end

  def initialize(user)
    @user = user
  end

  # The ranking winner of the angler's catches of each species in `fish_ids`
  # (with `measured` and `by_weight`), in one query: { fish_id => Catch }.
  def winners_for(fish_ids)
    scope = Catch.where(user_id: @user.id, fish_id: fish_ids).where(MEASURED_SQL)
    self.class.winners(scope).index_by(&:fish_id)
  end

  def best_for(fish_id) = winners_for([fish_id])[fish_id]

  def pb_for(fish_id) = best_for(fish_id)&.then { |winner| winner if winner.measured >= MIN_MEASURED }

  # S2F-151: one row of the logbook's "Your species" list. best_id, length,
  # weight and caught_at (where it was caught) are the ranking winner's, all nil
  # when no catch of the species has a length or weight. No spot or zone, ever.
  SpeciesRow = Data.define(:fish_id, :name, :catch_count, :best_id, :length, :weight, :caught_at) do
    def initialize(best_id:, length:, weight:, caught_at:, **rest)
      measured = !(length.nil? && weight.nil?)
      super(best_id: (best_id if measured), length:, weight:, caught_at: (caught_at if measured), **rest)
    end

    def best? = !best_id.nil?
  end

  # The owner's "Your species" rows for their logbook page `catches`: nil
  # with personal_bests off for them or no catch on the page.
  def self.species_summary_for(owner, catches)
    new(owner).species_summary if enabled?(owner) && catches.load.any?
  end

  # Every species the angler logged (private and public), by name, with its
  # catch count and best, in one query (species names joined in). Ranked over
  # all the angler's catches: ORDER_SQL puts a catch without a length or weight
  # last in either measure (and it never makes a species rank by weight), so
  # the winner is unmeasured only when the whole species is, and the
  # winners' `measured` count is then every catch of the species.
  #
  # `within`: catch ids to count and rank among instead of all of them (a year
  # of catches, SeasonReview); no ids, no rows and no query.
  def species_summary(within: nil)
    return [] if within == []

    scope = Catch.where(user_id: @user.id)
    scope = scope.where(id: within) if within
    self.class.winners(scope)
        .joins('INNER JOIN fishes ON fishes.id = ranked.fish_id')
        .order(Arel.sql('LOWER(fishes.name), fishes.name, ranked.fish_id'))
        .pluck('ranked.fish_id', 'fishes.name', 'ranked.measured', 'ranked.id', 'ranked.length', 'ranked.weight',
               'ranked.caught_at', 'ranked.caught_at_zone')
        .map { |*values, caught_at, zone| SpeciesRow.new(*values, CatchTime.local(caught_at, zone)) }
  end
end
