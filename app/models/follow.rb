# frozen_string_literal: true

# One-way follow relationship (Twitter-style, no approval). `follower` follows
# `followed`.
class Follow < ApplicationRecord
  belongs_to :follower, class_name: 'User'
  belongs_to :followed, class_name: 'User'

  validates :follower_id, uniqueness: { scope: :followed_id }
  validate :not_self

  after_create :notify_first_follower

  private

  def not_self
    errors.add(:followed_id, "can't be yourself") if follower_id.present? && follower_id == followed_id
  end

  # Celebrate the milestone the moment a member picks up their very first follower.
  def notify_first_follower
    return if Rails.env.test?
    return unless followed.email_enrolled?
    return unless followed.followers.count == 1 # this follow is their first

    FirstFollowerEmailJob.perform_async(id)
  end
end
