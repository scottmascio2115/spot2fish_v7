# frozen_string_literal: true

class User < ApplicationRecord
  has_many :user_spots, dependent: :destroy
  has_many :spots, through: :user_spots
  has_many :labels
  has_many :user_trips
  has_many :trips, through: :user_trips

  validates_uniqueness_of :email
  validates :agreed_to_terms, acceptance: { message: 'must be accepted' }

  # Include default devise modules. Others available are:
  # :confirmable, :lockable, :timeoutable and :omniauthable
  devise :database_authenticatable, :registerable,
         :recoverable, :rememberable, :validatable,
         :trackable

  def name
    email.split('@').first.capitalize
  end
end
