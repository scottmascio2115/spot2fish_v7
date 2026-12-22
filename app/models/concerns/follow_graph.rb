# frozen_string_literal: true

# The one-way (Twitter-style) follow graph for a User: the associations that
# describe who an angler follows and who follows them, plus the small API the
# app uses to read and mutate those edges. Extracted from User to keep that
# model lean. See Follow and FollowsController.
module FollowGraph
  extend ActiveSupport::Concern

  included do
    # delete_all: Follow runs callbacks on create only, and has no children.
    has_many :active_follows, class_name: 'Follow', foreign_key: :follower_id, inverse_of: :follower,
                              dependent: :delete_all
    has_many :passive_follows, class_name: 'Follow', foreign_key: :followed_id, inverse_of: :followed,
                               dependent: :delete_all
    has_many :following, through: :active_follows, source: :followed
    has_many :followers, through: :passive_follows, source: :follower
  end

  def follow(user)
    return if user == self || user.blank?

    active_follows.find_or_create_by(followed: user)
  end

  def unfollow(user)
    active_follows.where(followed: user).destroy_all
  end

  def following?(user)
    following.exists?(user.id)
  end

  # Connect a brand-new angler to the curated official accounts so their feed
  # is populated from day one. Runs from ConnectNewAnglerJob at sign-up, off
  # the request path. Follow uniqueness + the self-follow guard above
  # make this safe to call repeatedly.
  def follow_official_accounts
    User.official.where.not(id: id).find_each { |account| follow(account) }
  end
end
