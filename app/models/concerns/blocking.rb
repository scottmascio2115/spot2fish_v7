# frozen_string_literal: true

# The block graph for a User: who an angler has blocked and the small API the
# app uses to read and mutate those edges. Mirrors FollowGraph. See Block and
# BlocksController.
module Blocking
  extend ActiveSupport::Concern

  included do
    # delete_all: Block runs callbacks on create only, and has no children.
    has_many :active_blocks, class_name: 'Block', foreign_key: :blocker_id,
                             dependent: :delete_all, inverse_of: :blocker
    has_many :passive_blocks, class_name: 'Block', foreign_key: :blocked_id,
                              dependent: :delete_all, inverse_of: :blocked
    has_many :blocked_users, through: :active_blocks, source: :blocked
  end

  def block(user)
    return if user == self || user.blank?

    active_blocks.find_or_create_by(blocked: user)
  end

  def unblock(user)
    active_blocks.where(blocked: user).destroy_all
  end

  def blocked?(user)
    blocked_users.exists?(user.id)
  end

  # Ids of anglers this user has blocked (their content is hidden from this
  # user's feed/discover surfaces). Memoized per instance — controllers use it
  # several times while building one response.
  def blocked_user_ids
    @blocked_user_ids ||= active_blocks.pluck(:blocked_id)
  end

  # Ids of everyone this user has blocked or been blocked by: neither side
  # should see the other in the anglers directory or suggestion rails.
  def blocked_either_way_ids
    @blocked_either_way_ids ||= blocked_user_ids | passive_blocks.pluck(:blocker_id)
  end
end
