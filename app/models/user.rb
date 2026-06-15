# frozen_string_literal: true

class User < ApplicationRecord
  has_many :user_spots, dependent: :destroy
  has_many :spots, through: :user_spots
  has_many :trip_users
  has_many :trips, through: :trip_users
  has_many :chats

  # One-way follow graph
  has_many :active_follows, class_name: 'Follow', foreign_key: :follower_id, dependent: :destroy
  has_many :passive_follows, class_name: 'Follow', foreign_key: :followed_id, dependent: :destroy
  has_many :following, through: :active_follows, source: :followed
  has_many :followers, through: :passive_follows, source: :follower

  # Spots other anglers have shared with me
  has_many :spot_shares, dependent: :destroy
  has_many :shared_spots, through: :spot_shares, source: :spot

  validates_uniqueness_of :email
  validates :agreed_to_terms, acceptance: { message: 'must be accepted' }

  # Define a virtual attribute for spots_count
  attr_accessor :spots_count

  # Include default devise modules. Others available are:
  # :confirmable, :lockable, :timeoutable and :omniauthable
  devise :database_authenticatable, :registerable,
         :recoverable, :rememberable, :validatable,
         :trackable

  after_create :send_welcome_email

  def name
    email.split('@').first.capitalize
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

  private

  def send_welcome_email
    UserWelcomeJob.perform_async(id) unless Rails.env.test?
  end
end
