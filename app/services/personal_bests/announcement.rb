# frozen_string_literal: true

class PersonalBests
  # The notice line for a save that made `record` the winner of its species
  # over `previous_best` (S2F-150; S2F-154 for mixed measures). M is the
  # after-ranking's measure (weight when `by_weight`, else length) and O the
  # other one:
  #
  # - previous best without M (it cannot be compared), or the record short of
  #   it: no line;
  # - record M larger: "New personal best <Species>: <M> (was <M>, <Month YYYY>).";
  # - M equal, both have O and the record's is larger: the same line naming
  #   M then O for both catches ("22 in, 7 lb (was 22 in, 6 lb, ...)");
  # - M equal otherwise: "Ties your personal best <Species>: <M>.".
  #
  # Names only the species, the values and the old record's month, never a spot.
  class Announcement
    def initialize(record, previous_best, by_weight:)
      @record = record
      @previous = previous_best
      @main, @other = by_weight ? %i[weight length] : %i[length weight]
    end

    # The line, or nil when there is nothing to celebrate.
    def line
      return unless comparable?

      named = named_measures
      return "Ties your personal best #{species}: #{measurement(@record, @main)}." unless named

      "New personal best #{species}: #{measurements(@record, named)} " \
        "(was #{measurements(@previous, named)}, #{@previous.local_caught_at.strftime('%B %Y')})."
    end

    private

    def comparable?
      now, was = values(@main)
      now && was && now >= was
    end

    # The measures a new best names: M when it grew, M and O when M tied and O
    # grew; nil for a tie.
    def named_measures
      now, was = values(@main)
      return [@main] if now > was

      now, was = values(@other)
      [@main, @other] if now && was && now > was
    end

    def values(measure) = [@record, @previous].map { |record| record.public_send(measure) }

    def species = @record.fish.name.titleize

    def measurements(record, measures) = measures.map { |measure| measurement(record, measure) }.join(', ')

    # "15 in", "2.4 lb".
    def measurement(record, measure)
      unit = measure == :length ? Catch::LENGTH_UNIT : Catch::WEIGHT_UNIT
      number = ActiveSupport::NumberHelper.number_to_rounded(record.public_send(measure),
                                                             precision: 2, strip_insignificant_zeros: true)
      "#{number} #{unit}"
    end
  end
end
