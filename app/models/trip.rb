# frozen_string_literal: true

class Trip < ApplicationRecord
  has_many :trip_users
  has_many :users, through: :trip_users
  has_many :spot_trips
  has_many :spots, through: :spot_trips
  has_many :trip_emails

  accepts_nested_attributes_for :spots, reject_if: :all_blank, allow_destroy: true
  attr_accessor :emails

  validates :name, presence: true
  validates :start_date, presence: true
  validates :end_date, presence: true

  scope :ordered, -> { order(id: :desc) }

  after_create :trip_summary_kickoff_worker

  private

  def trip_summary_kickoff_worker
    TripSummaryKickoffJob.perform_async(id) unless Rails.env.test?
  end
end
