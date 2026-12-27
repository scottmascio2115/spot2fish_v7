# frozen_string_literal: true

class User < ApplicationRecord
  include SmokeAccount
  include PhotoModeratable
  include FollowGraph
  include Blocking
  include EmailPreferences

  # S2F-176 removed the code that used this column; a later card drops it.
  self.ignored_columns += %w[share_recheck_done_at]

  # delete_all: UserSpot has no callbacks or children (destroy_solely_owned_spots
  # below runs first, prepended, while the memberships still exist).
  has_many :user_spots, dependent: :delete_all
  has_many :spots, through: :user_spots
  # delete_all, not destroy: trip_users is a keyless join table (id: false),
  # so rows can't be destroyed one-by-one, and there are no callbacks to run.
  has_many :trip_users, dependent: :delete_all
  has_many :trips, through: :trip_users
  has_many :chats, dependent: :destroy
  has_many :posts, dependent: :destroy
  # delete_all: Like and Recast have no callbacks, attachments or children.
  has_many :likes, dependent: :delete_all
  has_many :recasts, dependent: :delete_all
  has_many :reports, dependent: :destroy
  has_many :comments, dependent: :destroy
  has_many :catches, dependent: :destroy
  has_many :spot_reports, dependent: :destroy
  # delete_all: DeviceToken has no callbacks or children.
  has_many :device_tokens, dependent: :delete_all
  has_one_attached :avatar
  moderates_photo :avatar
  accepts_image :avatar

  # Spots other anglers have shared with me
  # delete_all: SpotShare has no callbacks or children.
  has_many :spot_shares, dependent: :delete_all
  has_many :shared_spots, through: :spot_shares, source: :spot

  # Drop blanks and anything outside the known vocabulary so an edited form (or
  # crafted params) can't persist junk into the array column.
  before_validation :sanitize_fishing_styles

  # Spots are co-ownable (many-to-many via user_spots), so deleting an account
  # normally just removes the membership — but a spot losing its only owner
  # would linger ownerless on public surfaces (no author to render, nobody to
  # notify on reports). prepend: true runs this before the user_spots
  # dependent cascade erases the ownership evidence it checks.
  before_destroy :destroy_solely_owned_spots, prepend: true

  # Minimum age to create an account (COPPA: we exclude under-13s).
  MIN_AGE = 13

  # Angler profile vocabularies. Kept as plain constants (like MIN_AGE) so the
  # edit form, validations, and any display can share one source of truth.
  FISHING_STYLES = %w[
    Fly Spin Baitcasting Trolling Surf Ice Kayak
    Bass Saltwater Freshwater Tenkara Centerpin
  ].freeze

  EXPERIENCE_LEVELS = ['Beginner', 'Intermediate', 'Advanced', 'Pro / Guide'].freeze

  # Where a new angler came from (signup_source), set once at sign-up from the
  # session (SignupRef), never from a form. NULL means "not recorded". At most
  # 30 characters each (the column's limit).
  SIGNUP_SOURCES = %w[catch_share].freeze

  # Set on self-service sign-up to enforce the age gate. System-created
  # accounts (e.g. trip invites) leave this false and are exempt from the
  # birthdate requirement; the minimum-age check still runs whenever a
  # birthdate is present. spots_count is filled in by the admin top-users list.
  attr_accessor :age_gated, :spots_count

  validates :email, uniqueness: true
  validates :agreed_to_terms, acceptance: { message: 'must be accepted' }
  validates :birthdate, presence: true, if: :age_gated
  validate :meets_minimum_age
  validates :experience_level, inclusion: { in: EXPERIENCE_LEVELS }, allow_blank: true
  validates :signup_source, inclusion: { in: SIGNUP_SOURCES }, allow_nil: true

  # Include default devise modules. Others available are:
  # :timeoutable and :omniauthable
  #
  # :lockable — 10 consecutive failed sign-ins pause password sign-in for 30
  # minutes (config/initializers/devise.rb). SignInLock below limits what a
  # lock does: signed-in sessions are left alone.
  devise :database_authenticatable, :registerable,
         :recoverable, :rememberable, :validatable,
         :trackable, :confirmable, :lockable

  # After `devise`: narrows what a lock blocks.
  include SignInLock

  # After `devise`: overrides its notification hook for the two security notices.
  include AccountChangeNotices

  # Curated, clearly-labeled Spot2Fish accounts (e.g. "Spot2Fish Guides").
  # New users auto-follow these on signup and they seed the Discover feed.
  scope :official, -> { where(official: true) }

  # The founder's account — wears a unique "Founder" badge and is the first
  # account to follow every angler. There is only ever one in practice.
  scope :founder, -> { where(founder: true) }

  def self.founder_account
    founder.order(:id).first
  end

  # An angler with this many distinct items (posts + spots) currently under
  # review is blocked from posting until an admin clears them below the line.
  POSTING_SUSPENSION_THRESHOLD = 3

  def name
    display_name.presence || fallback_name
  end

  def age
    return nil if birthdate.blank?

    today = Date.current
    years = today.year - birthdate.year
    years -= 1 if ([today.month, today.day] <=> [birthdate.month, birthdate.day]).negative?
    years
  end

  # Blocked from creating new posts/spots while too many of their items are
  # flagged. Auto-lifts once an admin resolves reports below the threshold.
  def posting_suspended?
    under_review_content_count >= POSTING_SUSPENSION_THRESHOLD
  end

  private

  def destroy_solely_owned_spots
    spots.where.not(id: UserSpot.where.not(user_id: id).select(:spot_id)).destroy_all
  end

  # Derive a friendly handle from the email's leading letters (the run before
  # any "." / "_" / "+" / digit) so anglers who haven't set a display name don't
  # look like bots. Truncating at the first separator limits exposure to a single
  # leading token (usually a first name) rather than the full local-part. Falls
  # back to the id tag when there are no usable letters to work with.
  def fallback_name
    handle = email.to_s.split('@').first.to_s[/\A[a-z]+/i]
    handle.present? ? handle.capitalize : "Angler ##{id}"
  end

  def sanitize_fishing_styles
    self.fishing_styles = Array(fishing_styles).map { |s| s.to_s.strip }
                                               .compact_blank & FISHING_STYLES
  end

  # Distinct posts and spots authored by this user that have a pending report.
  def under_review_content_count
    posts.joins(:reports).where(reports: { status: :pending }).distinct.count +
      spots.joins(:reports).where(reports: { status: :pending }).distinct.count
  end

  def meets_minimum_age
    return if birthdate.blank?

    errors.add(:base, "You must be at least #{MIN_AGE} years old to use Spot2fish.") if age < MIN_AGE
  end

  # Devise hook: fires once the email is confirmed. We welcome anglers only after
  # they verify (real humans), not on raw account creation.
  def after_confirmation
    send_welcome_email
  end

  def send_welcome_email
    return if smoke_test?

    UserWelcomeJob.perform_later(id) if self.class.engagement_mail_enabled?
  end
end
