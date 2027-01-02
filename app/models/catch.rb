# frozen_string_literal: true

# A logged catch: the fish an angler landed at one of their spots, with optional
# measurements, bait, conditions, notes and a photo. Catches are private by
# default; marking one `public` surfaces it in the feed (where it can be liked
# and, via Reportable, flagged and auto-hidden like posts and spots).
class Catch < ApplicationRecord
  include Reportable
  include PhotoModeratable

  # Measurement units. The app is imperial: `length` is in inches, `weight` in
  # pounds. Stored as plain floats; these constants are the one place the
  # convention is documented and the labels the UI/Trophy read from.
  LENGTH_UNIT = 'in'
  WEIGHT_UNIT = 'lb'

  # How a catch was logged, when not through the plain form (nil). Set only by
  # the server: BiteModeController ('bite_mode'), and CatchesController#create
  # for a catch from the "What works here" link ('spot_patterns', S2F-062), from
  # the Log a catch button of the season page ('season_review', S2F-241) or of
  # Your baits ('my_baits', S2F-251) or from a form the smart catch form
  # prefilled, saved with the prefilled spot and bait unchanged or not
  # ('smart_form_kept'/'smart_form_changed', S2F-101); catch_params never
  # permits it. A plain marker for the admin panels
  # (AdminMetrics#bite_mode_stats, #spot_patterns_stats, #season_review_stats,
  # #my_baits_stats, #smart_catch_form_stats), never shown to members. Catches
  # from before S2F-040 are nil and count as form catches.
  LOGGED_VIA = %w[bite_mode spot_patterns season_review my_baits smart_form_kept smart_form_changed].freeze

  belongs_to :user
  belongs_to :spot, optional: true
  belongs_to :fish

  has_one_attached :photo
  moderates_photo :photo
  accepts_image :photo
  has_many :likes, as: :likeable, dependent: :destroy
  # A trophy points at its winning catch (FK NOT NULL). Destroying that catch
  # clears the trophy in the same transaction (avoids an FK violation); the
  # after_commit hook then re-awards the species from the surviving catches.
  has_many :trophies, dependent: :destroy

  # The time zone it was logged in (S2F-230), nil when not known: an unknown name
  # becomes nil for every writer. It hints at where the angler is, so no page,
  # answer or log shows it, only the day it gives (#local_caught_at).
  normalizes :caught_at_zone, with: ->(name) { CatchTime.zone_name(name) }

  validates :caught_at, presence: true
  validates :weight, numericality: { greater_than: 0 }, allow_nil: true
  validates :length, numericality: { greater_than: 0 }, allow_nil: true
  validates :logged_via, inclusion: { in: LOGGED_VIA }, allow_nil: true

  after_destroy :reevaluate_trophies
  # A phone may send a deleted catch again: its UUID is remembered in the same
  # transaction, so it stays deleted (S2F-205). Not when the account is being
  # deleted: User is the only model that destroys catches through an
  # association, and nothing of that angler's is kept.
  after_destroy :remember_client_uuid, if: -> { client_uuid && !destroyed_by_association }
  # A catch competes for its species' length/weight trophies, so re-award on
  # every change. We hook `after_save`/`after_destroy` (not after_commit) so the
  # award runs in the same transaction as the catch — and because `has_one_attached`
  # is declared above, ActiveStorage has already persisted the photo attachment by
  # the time the awarder's `joins(:photo_attachment)` eligibility check runs.
  after_save :reevaluate_trophies

  scope :ordered, -> { order(caught_at: :desc) }
  scope :shared_publicly, -> { where(public: true) }
  # Catches still allowed to hold a trophy (not revoked by a moderator).
  scope :trophy_eligible, -> { where(trophy_revoked_at: nil) }
  # Every rule a catch must meet to hold a trophy, apart from having the
  # measurement and a photo (TrophyAwarder adds those per category): not
  # revoked, public, and not hidden pending review. The one definition the
  # awarder and `rake trophies:reevaluate_private` both read.
  scope :can_hold_trophy, -> { trophy_eligible.shared_publicly.not_under_review }

  # Catches `user` is allowed to see: their own, plus anyone's public catches.
  scope :visible_to, lambda { |user|
    where('catches.public = TRUE OR catches.user_id = :uid', uid: user&.id)
  }

  def viewable_by?(user)
    public? || (user.present? && user_id == user.id)
  end

  # caught_at where the fish was caught, in UTC without a zone. Every date of a
  # catch that anyone is shown is read from this.
  def local_caught_at = CatchTime.local(caught_at, caught_at_zone)

  # A report on this catch was filed, resolved or withdrawn (Report calls
  # this). A catch under review cannot hold a trophy, so the species is
  # re-awarded: to the next eligible catch when a review starts, back to this
  # one, if it still qualifies, when the review clears.
  def review_changed
    TrophyAwarder.reevaluate_for(fish_id)
  end

  private

  def remember_client_uuid = ClientCatch.remember_deleted(user_id, client_uuid)

  # Re-award the current species, plus the previous one if the catch was moved to
  # a different species (so the old species doesn't keep a stale trophy).
  # The current species gets the catch itself, so a save that beats another
  # angler's record can queue their notice (TrophyBeatenNotice); the old
  # species gets the id and never notifies. A destroyed catch holds nothing,
  # so it can never be the new holder that a notice needs.
  def reevaluate_trophies
    TrophyAwarder.reevaluate_for(self)
    return unless saved_change_to_fish_id?

    previous = fish_id_before_last_save
    TrophyAwarder.reevaluate_for(previous) if previous
  end
end
