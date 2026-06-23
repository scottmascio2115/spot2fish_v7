# frozen_string_literal: true

# Per-login ranking seed shared by the surfaces that order content/anglers with a
# deterministic jitter (FeedRanker, AnglerRanker). Stable within a session so
# paginated requests keep the same order, but rotates each login since it derives
# from current_sign_in_at. Falls back to the user id alone when sign-in time is
# blank, keeping the order deterministic for that edge case.
module RankingSeed
  extend ActiveSupport::Concern

  private

  def ranking_seed
    current_user.current_sign_in_at.to_i ^ current_user.id
  end
end
