# frozen_string_literal: true

class Trip < ApplicationRecord
  # Nil for trips created before the column existed (until
  # `rake trips:backfill_creators` runs) and for trips whose creator's account
  # was deleted.
  belongs_to :creator, class_name: 'User', optional: true
  has_many :trip_users, dependent: :delete_all # the foreign key cascades too
  has_many :users, through: :trip_users
  has_many :spot_trips, dependent: :delete_all # the foreign key cascades too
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

  # Trip invites are off. The emails typed into the trip form are stored
  # (trip_emails) but nobody is invited: no account is created for them, nobody
  # is added to the trip, and no push or email goes out.
  #
  # This has always been the outcome in practice -- the kickoff job ran before
  # the invited emails were saved, so it found nobody to invite -- but only by
  # accident of timing. A durable queue runs the job a moment later, when the
  # emails are there, which would have switched invites on. So the switch is now
  # explicit, and creating a trip enqueues nothing.
  INVITES_ENABLED = false

  after_create :trip_summary_kickoff_worker

  # Only the creator can delete a trip. A trip with no recorded creator keeps
  # the old rule (any member), so legacy trips are never left undeletable.
  def deletable_by?(user)
    return false unless user

    creator_id.nil? ? trip_users.exists?(user_id: user.id) : creator_id == user.id
  end

  private

  def trip_summary_kickoff_worker
    TripSummaryKickoffJob.perform_later(id) if INVITES_ENABLED
  end
end
