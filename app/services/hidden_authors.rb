# frozen_string_literal: true

# The anglers whose content one viewer's feed leaves out: anyone on either side
# of a block with the viewer (Blocking#blocked_either_way_ids, memoized on the
# viewer; `where.not(x: [])` is a no-op) and smoke-test accounts other than the
# viewer (a subquery, so it never grows with throwaway sign-ups). The viewer's
# own id is in neither set, so a smoke-test viewer keeps their own items.
#
# Read-side only: a follow or spot share that outlived a block is filtered
# here, never deleted. Used by FeedSources for every pool and scope.
class HiddenAuthors
  def initialize(viewer)
    @viewer = viewer
  end

  # Leaves out rows whose `user_id` (or `table.user_id`, for a joined table) is
  # a hidden author.
  def exclude(scope, table = nil)
    scope.where.not(user_id_condition(table, @viewer.blocked_either_way_ids))
         .where.not(user_id_condition(table, smoke_account_ids))
  end

  # Leaves out spots owned by a hidden author (the pattern Discover uses).
  def exclude_owners(scope)
    scope.where.not(id: UserSpot.spot_ids_of(@viewer.blocked_either_way_ids))
         .where.not(id: UserSpot.spot_ids_of(smoke_account_ids))
  end

  private

  def user_id_condition(table, ids)
    table ? { table => { user_id: ids } } : { user_id: ids }
  end

  def smoke_account_ids
    User.smoke_accounts.where.not(id: @viewer.id).select(:id)
  end
end
