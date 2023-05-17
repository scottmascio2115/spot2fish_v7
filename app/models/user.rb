# frozen_string_literal: true

class User < ApplicationRecord
  has_many :user_spots, dependent: :destroy
  has_many :spots, through: :user_spots
  has_many :labels
  validates_uniqueness_of :email
  validate :terms_of_service_value

  # Include default devise modules. Others available are:
  # :confirmable, :lockable, :timeoutable and :omniauthable
  devise :database_authenticatable, :registerable,
         :recoverable, :rememberable, :validatable,
         :trackable

  def name
    email.split('@').first.capitalize
  end

  def terms_of_service_value
    return unless agreed_to_terms != true

    errors.add(:agreed_to_terms, 'Should be selected/True')
  end
end
