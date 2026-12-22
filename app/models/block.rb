# frozen_string_literal: true

# One angler blocking another (App Store UGC requirement: users must be able
# to block abusive users). Blocking severs the follow relationship in both
# directions, hides the pair's content from each other both ways (feed,
# discover, directory, permalinks: `blocked_either_way_ids`), and stops the
# pair from following or commenting on each other while the block stands. See
# Blocking (User concern) and BlocksController.
class Block < ApplicationRecord
  belongs_to :blocker, class_name: 'User'
  belongs_to :blocked, class_name: 'User'

  validates :blocker_id, uniqueness: { scope: :blocked_id }
  validate :not_self

  after_create :sever_followships
  after_create :sever_spot_shares

  # Whether a block exists between the two users in either direction.
  def self.between?(user, other)
    return false if user.blank? || other.blank?

    where(blocker: user, blocked: other).or(where(blocker: other, blocked: user)).exists?
  end

  private

  def not_self
    errors.add(:blocked_id, "can't be yourself") if blocker_id.present? && blocker_id == blocked_id
  end

  # A block ends the relationship both ways — neither side keeps the other in
  # their feed via a lingering follow edge.
  def sever_followships
    Follow.where(follower_id: blocker_id, followed_id: blocked_id)
          .or(Follow.where(follower_id: blocked_id, followed_id: blocker_id))
          .destroy_all
  end

  # A shared spot hands its recipient the exact coordinates. Sharing is only
  # ever allowed with anglers the owner follows (SpotsController#spot_params),
  # and the block has just ended that follow — so end the shares between the
  # pair too, both ways, or the blocked angler keeps the honey hole.
  def sever_spot_shares
    SpotShare.where(user_id: blocked_id, spot_id: UserSpot.where(user_id: blocker_id).select(:spot_id))
             .or(SpotShare.where(user_id: blocker_id, spot_id: UserSpot.where(user_id: blocked_id).select(:spot_id)))
             .destroy_all
  end
end
