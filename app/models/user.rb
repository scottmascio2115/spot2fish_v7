# frozen_string_literal: true

class User < ApplicationRecord
  has_many :user_spots, dependent: :destroy
  has_many :spots, through: :user_spots
  has_many :labels
  has_many :trip_users
  has_many :trips, through: :trip_users
  has_many :chats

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

  private

  def send_welcome_email
    UserWelcomeJob.perform_async(id) unless Rails.env.test?
  end
end
