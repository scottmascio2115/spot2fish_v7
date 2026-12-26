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
  # trip_emails (the old Emails field's addresses) has a foreign key to trips and
  # no model. Until S2F-074 drops the table, a trip's rows go with it; once the
  # table is gone (or after a rollback to this release) this is a no-op.
  # Remove this callback after S2F-074 is released.
  before_destroy :delete_stored_invite_emails

  accepts_nested_attributes_for :spots, reject_if: :all_blank, allow_destroy: true

  validates :name, presence: true
  validates :start_date, presence: true
  validates :end_date, presence: true

  scope :ordered, -> { order(id: :desc) }

  # The trip's spots by name, ties by id, in one query: the trip page's spot
  # cards and its Forecast card (TripForecast) both list them this way, so
  # the two always agree (S2F-155). spot_trips has no id or timestamps, so
  # the order spots were added is not recorded.
  def ordered_spots
    spots.order(:name, :id)
  end

  # Only the creator can delete a trip. A trip with no recorded creator keeps
  # the old rule (any member), so legacy trips are never left undeletable.
  def deletable_by?(user)
    return false unless user

    creator_id.nil? ? trip_users.exists?(user_id: user.id) : creator_id == user.id
  end

  private

  def delete_stored_invite_emails
    return unless self.class.connection.select_value("SELECT to_regclass('trip_emails')")

    self.class.connection.exec_delete(
      self.class.sanitize_sql(['DELETE FROM trip_emails WHERE trip_id = ?', id]), 'Trip stored invite emails'
    )
  end
end
