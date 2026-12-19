# frozen_string_literal: true

# A bite report: how a spot fished when an angler walked off the water, in one
# of four words, with an optional short note and, in winter, the ice thickness
# (S2F-089). It is crew news, not a public post: the author always sees their
# own, and someone else sees it only while it is fresh (CREW_WINDOW) and only
# if they own the spot or follow the author. It has no coordinates of its own
# and never renders a location; there is deliberately no public or feed scope.
#
# Like any feed item it can be reported (Reportable) and is hidden from
# everyone but its author the moment it is.
class SpotReport < ApplicationRecord
  include Reportable

  # Display text per bite; "none" reads as a real result, not a blank.
  BITE_LABELS = { 'none' => 'Skunked (no bites)', 'slow' => 'Slow', 'good' => 'Good', 'hot' => 'Hot' }.freeze
  NOTE_MAX = 140
  ICE_MAX_IN = 60
  # One report per angler per spot in this window, and DAILY_LIMIT in a rolling day.
  REPEAT_WINDOW = 6.hours
  DAILY_LIMIT = 20
  # How long, and how many, reports the crew sees at a spot.
  CREW_WINDOW = 7.days
  CREW_LIMIT = 3

  belongs_to :spot
  belongs_to :user

  # Prefixed: a bare `none` scope would replace ActiveRecord's QueryMethods#none.
  enum :bite, { none: 0, slow: 1, good: 2, hot: 3 }, prefix: true, validate: true

  before_validation :normalize_note

  validates :note, length: { maximum: NOTE_MAX }
  validates :ice_thickness_in, numericality: { greater_than: 0, less_than_or_equal_to: ICE_MAX_IN }, allow_nil: true
  validate :ice_thickness_has_one_decimal
  validate :spot_viewable, on: :create
  validate :not_repeated_at_spot, on: :create
  validate :within_daily_limit, on: :create

  scope :fresh, -> { where(created_at: CREW_WINDOW.ago..) }
  scope :by_real_anglers, -> { joins(:user).merge(User.where(smoke_test: false)) }
  # Neither the viewer's own reports nor anyone on the other side of a block.
  scope :from_others_than, ->(viewer) { where.not(user_id: [viewer.id, *viewer.blocked_either_way_ids]) }

  # The reports at `spot` that `viewer` sees as crew news: at most CREW_LIMIT,
  # newest first, never their own. Same rule as #viewable_by?, in SQL.
  def self.crew_recent(spot, viewer)
    return none unless viewer && spot.viewable_by?(viewer)

    reports = where(spot:).fresh.not_under_review.by_real_anglers.from_others_than(viewer)
    reports = reports.where(user_id: viewer.following.select(:id)) unless spot.owned_by?(viewer)
    reports.order(created_at: :desc, id: :desc).limit(CREW_LIMIT).preload(:user)
  end

  # The author always; anyone else only as crew (see the class comment).
  # Admins get nothing extra here: the moderation queue is their view.
  def viewable_by?(viewer)
    return false unless viewer
    return true if user_id == viewer.id

    crew_visible_to?(viewer)
  end

  private

  def crew_visible_to?(viewer)
    current? && crew?(viewer)
  end

  # Fresh, from a real angler, and not hidden for review.
  def current?
    created_at >= CREW_WINDOW.ago && !user.smoke_test? && !under_review?
  end

  # Owns the spot or follows the author, can see the spot, and no block either way.
  def crew?(viewer)
    viewer.blocked_either_way_ids.exclude?(user_id) &&
      spot.viewable_by?(viewer) &&
      (spot.owned_by?(viewer) || viewer.following?(user))
  end

  # Plain text, one line: never html_safe, never auto-linked.
  def normalize_note
    self.note = note.to_s.squish.presence
  end

  # The column keeps one decimal and would silently round 4.25 to 4.3, so the
  # check reads the value as given.
  def ice_thickness_has_one_decimal
    given = BigDecimal(ice_thickness_in_before_type_cast.to_s, exception: false)
    return if given.nil? || given.round(1) == given

    errors.add(:ice_thickness_in, 'can have at most one decimal place')
  end

  def spot_viewable
    return unless spot && user
    return if spot.viewable_by?(user)

    errors.add(:spot, 'is not one you can see')
  end

  def not_repeated_at_spot
    return unless SpotReport.exists?(user_id:, spot_id:, created_at: REPEAT_WINDOW.ago..)

    errors.add(:base, "You reported this spot in the last #{REPEAT_WINDOW.in_hours.to_i} hours")
  end

  def within_daily_limit
    return if SpotReport.where(user_id:, created_at: 1.day.ago..).count < DAILY_LIMIT

    errors.add(:base, "You've posted #{DAILY_LIMIT} bite reports today")
  end
end
