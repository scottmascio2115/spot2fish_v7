# frozen_string_literal: true

# One-way follow relationship (Twitter-style, no approval). `follower` follows
# `followed`.
class Follow < ApplicationRecord
  belongs_to :follower, class_name: 'User'
  belongs_to :followed, class_name: 'User'

  validates :follower_id, uniqueness: { scope: :followed_id }
  validate :not_self
  validate :not_blocked

  after_create :notify_first_follower
  after_create :push_new_follower

  private

  def not_self
    errors.add(:followed_id, "can't be yourself") if follower_id.present? && follower_id == followed_id
  end

  # A block in either direction bars the follow — the blocked side can't
  # re-attach themselves to the blocker's feed (or vice versa).
  def not_blocked
    errors.add(:base, "You can't follow this angler.") if Block.between?(follower, followed)
  end

  # Celebrate the milestone the moment a member picks up their very first follower.
  def notify_first_follower
    return unless self.class.engagement_mail_enabled?
    return unless followed.email_enrolled?
    return unless followed.followers.count == 1 # this follow is their first

    FirstFollowerEmailJob.perform_later(id)
  end

  def push_new_follower
    PushNotifier.notify(followed,
                        title: 'New follower',
                        body: "#{follower.name} started following you",
                        url: "/profiles/#{follower_id}")
  end
end
