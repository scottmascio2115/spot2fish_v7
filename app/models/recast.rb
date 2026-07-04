# frozen_string_literal: true

# A user re-sharing another angler's Post to their own crew's feed (the
# fishing-themed "repost"). Post-specific and one-per-user-per-post, mirroring
# Like's uniqueness. The recast's own created_at is what surfaces it fresh in
# the feed's authored pool (see FeedSources#recast_tuples).
class Recast < ApplicationRecord
  belongs_to :user
  belongs_to :post

  validates :user_id, uniqueness: { scope: :post_id }

  # Recasts whose underlying post is still feed-visible (joins posts so callers
  # can order/pluck the recast's own columns).
  scope :visible, -> { joins(:post).merge(Post.not_under_review) }
end
