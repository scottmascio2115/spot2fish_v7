# frozen_string_literal: true

# A user-authored comment on a commentable (Post or Spot). Comments are likeable
# (polymorphic Like) and surface in popularity order under their parent. Like
# posts/spots/catches, a comment is hidden from the feed the moment it's
# reported, until an admin reviews it (see Reportable).
class Comment < ApplicationRecord
  include Reportable

  belongs_to :commentable, polymorphic: true
  belongs_to :user
  has_many :likes, as: :likeable, dependent: :destroy

  validates :body, presence: true, length: { maximum: 1000 }

  after_create :notify_post_author

  # Hides comments authored by anglers the viewer has a block with, either way
  # (the viewer blocked them, or they blocked the viewer). nil viewer (or no
  # blocks) is a no-op so admin/unfiltered surfaces keep seeing everything.
  # `blocked_either_way_ids` is memoized on the viewer: one read per request.
  scope :visible_to, lambda { |viewer|
    ids = viewer&.blocked_either_way_ids
    ids.present? ? where.not(user_id: ids) : all
  }

  # Most-liked first; ties broken by newest so a fresh comment surfaces at the
  # top of its engagement tier (likes carry no counter cache, so count inline).
  scope :most_liked, lambda {
    left_joins(:likes)
      .group(:id)
      .order(Arel.sql('COUNT(likes.id) DESC'), created_at: :desc)
  }

  # A comment is only as visible as the thing it was left on: a comment on a
  # private (or not-shared-with-you) spot can't be liked or reported by someone
  # who can't see that spot. LikesController and ReportsController consult this.
  def viewable_by?(user)
    !commentable.respond_to?(:viewable_by?) || commentable.viewable_by?(user)
  end

  private

  # Nudge a post's author back in when someone comments on their post (posts only;
  # spot comments aren't notified). Never email yourself or an opted-out author.
  # Push consent is the device token itself, so it isn't gated on email_enrolled.
  def notify_post_author
    return unless commentable.is_a?(Post)

    author = commentable.user
    return if author == user

    PushNotifier.notify(author,
                        title: 'New comment',
                        body: "#{user.name} commented on your post",
                        url: "/posts/#{commentable.id}")

    return unless self.class.engagement_mail_enabled?
    return unless author.email_enrolled?

    CommentNotificationJob.perform_later(id)
  end
end
