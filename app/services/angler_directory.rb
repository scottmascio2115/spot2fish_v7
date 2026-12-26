# frozen_string_literal: true

# One page of the Anglers directory: the "who's who" ranking for the most
# recently active anglers (AnglerCandidates), then everyone else by how recently
# they were here. Builds records for the ranked window and the page only.
class AnglerDirectory
  PER_PAGE = 30

  def initialize(anglers, viewer:, seed:)
    @candidates = AnglerCandidates.new(anglers)
    @viewer = viewer
    @seed = seed
  end

  def page(number)
    ids = Kaminari.paginate_array(ordered_ids).page(number).per(PER_PAGE)
    records = User.where(id: ids.to_a).with_attached_avatar.index_by(&:id)
    Kaminari.paginate_array(ids.filter_map { |id| records[id] },
                            limit: PER_PAGE, offset: ids.offset_value, total_count: ids.total_count)
  end

  private

  def ordered_ids
    ranked = AnglerRanker.rank(@candidates.window, viewer: @viewer, seed: @seed, profile: :directory)
    ranked.map(&:id) + @candidates.rest_ids
  end
end
