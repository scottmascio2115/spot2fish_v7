# frozen_string_literal: true

class Trip < ApplicationRecord
  # Nil for trips created before the column existed (until
  # `rake trips:backfill_creators` runs) and for trips whose creator's account
  # was deleted.
  belongs_to :creator, class_name: 'User', optional: true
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

  # Only the creator can delete a trip. A trip with no recorded creator keeps
  # the old rule (any member), so legacy trips are never left undeletable.
  def deletable_by?(user)
    return false unless user

    creator_id.nil? ? trip_users.exists?(user_id: user.id) : creator_id == user.id
  end

  private

  def trip_summary_kickoff_worker
    TripSummaryKickoffJob.perform_async(id) unless Rails.env.test?
  end
end
