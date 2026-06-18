# frozen_string_literal: true

class User < ApplicationRecord
  has_many :user_spots, dependent: :destroy
  has_many :spots, through: :user_spots
  has_many :trip_users
  has_many :trips, through: :trip_users
  has_many :chats
  has_many :posts, dependent: :destroy
  has_many :likes, dependent: :destroy
  has_many :reports, dependent: :destroy
  has_many :comments, dependent: :destroy
  has_many :catches, dependent: :destroy
  has_one_attached :avatar

  # One-way follow graph
  has_many :active_follows, class_name: 'Follow', foreign_key: :follower_id, dependent: :destroy
  has_many :passive_follows, class_name: 'Follow', foreign_key: :followed_id, dependent: :destroy
  has_many :following, through: :active_follows, source: :followed
  has_many :followers, through: :passive_follows, source: :follower

  # Spots other anglers have shared with me
  has_many :spot_shares, dependent: :destroy
  has_many :shared_spots, through: :spot_shares, source: :spot

  # Minimum age to create an account (COPPA: we exclude under-13s).
  MIN_AGE = 13

  # Set on self-service sign-up to enforce the age gate. System-created
  # accounts (e.g. trip invites) leave this false and are exempt from the
  # birthdate requirement; the minimum-age check still runs whenever a
  # birthdate is present.
  attr_accessor :age_gated

  validates_uniqueness_of :email
  validates :agreed_to_terms, acceptance: { message: 'must be accepted' }
  validates :birthdate, presence: true, if: :age_gated
  validate :meets_minimum_age

  # Define a virtual attribute for spots_count
  attr_accessor :spots_count

  # Include default devise modules. Others available are:
  # :confirmable, :lockable, :timeoutable and :omniauthable
  devise :database_authenticatable, :registerable,
         :recoverable, :rememberable, :validatable,
         :trackable

  after_create :send_welcome_email

  # Curated, clearly-labeled Spot2Fish accounts (e.g. "Spot2Fish Guides").
  # New users auto-follow these on signup and they seed the Discover feed.
  scope :official, -> { where(official: true) }

  # An angler with this many distinct items (posts + spots) currently under
  # review is blocked from posting until an admin clears them below the line.
  POSTING_SUSPENSION_THRESHOLD = 3

  def self.official_accounts
    official.order(:id)
  end

  def name
    return display_name if display_name.present?

    email.split('@').first.capitalize
  end

  def liked?(likeable)
    likes.exists?(likeable: likeable)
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
  # is populated from day one. Follow uniqueness + the self-follow guard above
  # make this safe to call repeatedly.
  def follow_official_accounts
    User.official.where.not(id: id).find_each { |account| follow(account) }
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

  # Distinct posts and spots authored by this user that have a pending report.
  def under_review_content_count
    posts.joins(:reports).where(reports: { status: :pending }).distinct.count +
      spots.joins(:reports).where(reports: { status: :pending }).distinct.count
  end

  def meets_minimum_age
    return if birthdate.blank?

    errors.add(:base, "You must be at least #{MIN_AGE} years old to use Spot2fish.") if age < MIN_AGE
  end

  def send_welcome_email
    UserWelcomeJob.perform_async(id) unless Rails.env.test?
  end
end
