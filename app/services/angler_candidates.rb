# frozen_string_literal: true

# Which anglers are worth ranking. AnglerRanker scores records in memory, so
# handing it every angler makes each visit slower with every sign-up (the load
# test, script/load_test.rb, caught that at 5,000). It gets the WINDOW most
# recently active ones instead; with fewer anglers than that, it gets them all.
class AnglerCandidates
  WINDOW = 500

  def initialize(scope)
    @scope = scope
  end

  # The records to rank, avatars preloaded.
  def window = by_activity.limit(WINDOW).with_attached_avatar.to_a

  # Ids of everyone past the window, most recently active first, so a directory
  # can still list them after the ranked ones.
  def rest_ids = by_activity.offset(WINDOW).pluck(:id)

  private

  def by_activity = @scope.order(Arel.sql('users.last_sign_in_at DESC NULLS LAST'), id: :desc)
end
