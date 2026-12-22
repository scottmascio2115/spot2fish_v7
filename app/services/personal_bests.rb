# frozen_string_literal: true

# Personal bests (S2F-150): an angler's best measured catch of each species.
#
# The ranking rule, the one place it lives: among one angler's catches of one
# species that have a length or a weight (private, public and under review
# alike: the record is the angler's own), the longest wins; ties go to the
# heavier (no weight ranks below any weight), then the newer caught_at, then
# the higher id. With no length in the species, the heaviest wins. The winner
# is a PB only once the angler has MIN_MEASURED such catches of the species.
#
# To a viewer who is not the catch's owner (S2F-152), only the owner's public,
# not-under-review measured catches rank, for the winner and the count alike:
# the chip then tells others nothing the public cards do not already show.
#
# Computed at render time, never stored. SpotPatterns ranks with the same
# rule (.sort_key); S2F-151/152 build on this interface.
class PersonalBests
  ORDER_SQL = 'catches.length DESC NULLS LAST, catches.weight DESC NULLS LAST, ' \
              'catches.caught_at DESC, catches.id DESC'
  MEASURED_SQL = 'catches.length IS NOT NULL OR catches.weight IS NOT NULL'
  MIN_MEASURED = 2

  # Which of a page's catches are PBs: answers #pb? without asking again.
  Result = Struct.new(:ids) do
    def pb?(record) = ids.include?(record.id)
  end

  # The ORDER_SQL ranking as a Ruby key, for `max_by` over measured rows
  # (anything answering id, length, weight and caught_at). A stored weight is
  # always > 0, so counting a missing one as 0 matches NULLS LAST.
  def self.sort_key(row) = [row.length ? 1 : 0, row.length || 0, row.weight || 0, row.caught_at, row.id]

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
  # measured catches as `measured`: a FROM (subquery) AS ranked relation.
  def self.winners(scope)
    partition = 'PARTITION BY catches.user_id, catches.fish_id'
    ranked = scope.select("catches.*, ROW_NUMBER() OVER (#{partition} ORDER BY #{ORDER_SQL}) AS rank, " \
                          "COUNT(*) OVER (#{partition}) AS measured")
    Catch.from(ranked, :ranked).select('ranked.*').where('ranked.rank = 1')
  end

  # The notice line for `record`, the ranking winner after its save, when
  # `previous_best` was the winner before it; nil without one. Names only the
  # species, the values and the old record's month, never a spot.
  def self.announcement_for(record, previous_best:)
    return unless previous_best

    measure = record.length ? :length : :weight
    species = record.fish.name.titleize
    value = measurement(record, measure)
    if record.length == previous_best.length && record.weight == previous_best.weight
      return "Ties your personal best #{species}: #{value}."
    end

    "New personal best #{species}: #{value} " \
      "(was #{measurement(previous_best, measure)}, #{previous_best.caught_at.strftime('%B %Y')})."
  end

  # "15 in", "2.4 lb": the preferred measure, else the one the catch has.
  def self.measurement(record, measure)
    measure = :weight if record.length.nil?
    unit = measure == :length ? Catch::LENGTH_UNIT : Catch::WEIGHT_UNIT
    number = ActiveSupport::NumberHelper.number_to_rounded(record.public_send(measure),
                                                           precision: 2, strip_insignificant_zeros: true)
    "#{number} #{unit}"
  end
  private_class_method :measurement

  def initialize(user)
    @user = user
  end

  # The ranking winner of the angler's catches of each species in `fish_ids`
  # (with `measured`), in one query: { fish_id => Catch }.
  def winners_for(fish_ids)
    scope = Catch.where(user_id: @user.id, fish_id: fish_ids).where(MEASURED_SQL)
    self.class.winners(scope).index_by(&:fish_id)
  end

  def best_for(fish_id) = winners_for([fish_id])[fish_id]

  def pb_for(fish_id) = best_for(fish_id)&.then { |winner| winner if winner.measured >= MIN_MEASURED }

  # S2F-151: one row of the logbook's "Your species" list. best_id, length,
  # weight and caught_at are the ranking winner's, all nil when no catch of
  # the species has a length or weight. No spot field, ever.
  SpeciesRow = Data.define(:fish_id, :name, :catch_count, :best_id, :length, :weight, :caught_at) do
    def initialize(best_id:, length:, weight:, caught_at:, **rest)
      measured = !(length.nil? && weight.nil?)
      super(best_id: (best_id if measured), length:, weight:, caught_at: (caught_at.in_time_zone if measured), **rest)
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
  # last, so the winner is unmeasured only when the whole species is, and the
  # winners' `measured` count is then every catch of the species.
  def species_summary
    self.class.winners(Catch.where(user_id: @user.id))
        .joins('INNER JOIN fishes ON fishes.id = ranked.fish_id')
        .order(Arel.sql('LOWER(fishes.name), fishes.name, ranked.fish_id'))
        .pluck('ranked.fish_id', 'fishes.name', 'ranked.measured', 'ranked.id', 'ranked.length', 'ranked.weight',
               'ranked.caught_at')
        .map { |values| SpeciesRow.new(*values) }
  end
end
