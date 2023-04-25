# frozen_string_literal: true

class User < ApplicationRecord
  has_many :user_spots, dependent: :destroy
  has_many :spots, through: :user_spots

  # Include default devise modules. Others available are:
  # :confirmable, :lockable, :timeoutable, :trackable and :omniauthable
  devise :database_authenticatable, :registerable,
         :recoverable, :rememberable, :validatable

  def name
    email.split('@').first.capitalize
  end
end
