# frozen_string_literal: true

class PersonalBests
  # What a save or a delete did to an angler's personal bests (S2F-150), for
  # CatchesController: the winners of the touched species before and after,
  # the notice line, and the catches whose PB status changed (their cards are
  # replaced in the turbo stream). Two queries, one per capture.
  class Change
    # With personal_bests on for the saver: a Change with the before taken;
    # nil otherwise. Species ids may come from the form (only digits count).
    def self.start(user, *fish_ids)
      new(user, fish_ids).tap(&:capture_before) if PersonalBests.enabled?(user)
    end

    def initialize(user, fish_ids)
      @bests = PersonalBests.new(user)
      @fish_ids = fish_ids.filter_map { |id| id.to_s[/\A\d+\z/]&.to_i }.uniq
    end

    def capture_before = @before = @bests.winners_for(@fish_ids)

    def capture_after
      @changed_catches = {}
      @after = @bests.winners_for(@fish_ids)
    end

    # After capture_after: is `record` a PB now? (The stream renders with it.)
    def pb?(record) = pb_ids(@after).include?(record.id)

    # The notice line when `record` became the winner of its species and a
    # different measured catch held it before; nil otherwise.
    def announcement(record)
      before = @before&.fetch(record.fish_id, nil)
      return unless @after && before && before.id != record.id && @after[record.fish_id]&.id == record.id

      PersonalBests.announcement_for(record, previous_best: before, by_weight: @after[record.fish_id].by_weight)
    end

    # The success notice after the save or delete, with the line if any.
    def notice(text, record)
      capture_after
      [text, announcement(record)].compact.join(' ')
    end

    # The catches, other than `except`, that gained or lost the PB. Loaded once:
    # the controller asks before the stream does (S2F-162).
    def changed_catches(except: nil)
      return [] unless @after

      @changed_catches[except&.id] ||= load_changed((pb_ids(@before) ^ pb_ids(@after)) - [except&.id])
    end

    private

    def load_changed(ids)
      return [] if ids.empty?

      Catch.where(id: ids).includes(:fish, :spot, :user, :likes).with_attached_photo.order(:id).to_a
    end

    def pb_ids(winners)
      Set.new(winners.to_h.values.select { |winner| winner.measured >= MIN_MEASURED }.map(&:id))
    end
  end
end
