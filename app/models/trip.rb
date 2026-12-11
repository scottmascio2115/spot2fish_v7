# frozen_string_literal: true

class Trip < ApplicationRecord
  has_many :trip_users
  has_many :users, through: :trip_users
  has_many :spot_trips
  has_many :spots, through: :spot_trips
  # trip_emails carries a foreign key to trips, so a trip with invited emails
  # can only be deleted once those rows are gone.
  has_many :trip_emails, dependent: :destroy

  accepts_nested_attributes_for :spots, reject_if: :all_blank, allow_destroy: true
  attr_accessor :emails

  validates :name, presence: true
  validates :start_date, presence: true
  validates :end_date, presence: true

  scope :ordered, -> { order(id: :desc) }

  after_create :trip_summary_kickoff_worker

  private

  def trip_summary_kickoff_worker
    TripSummaryKickoffJob.perform_later(id) unless Rails.env.test?
  end
end
