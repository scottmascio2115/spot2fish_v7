# frozen_string_literal: true

# What photo moderation did with one stored file (ModeratePhotoJob):
#
#   safe     Azure Content Safety analysed it and found nothing
#   flagged  it was analysed and reported or purged
#   failed   every attempt errored; `attempts` counts how many jobs gave up
#
# A moderated photo with no row was never screened: the job was never enqueued
# (photos uploaded before the upload-ordering fix), was lost, or is still
# running. PhotoModerationSweep finds those, and `failed` ones that have
# attempts left, and puts them through the job again.
#
# Holds no image data and no verdict detail: a blob id, a status and a count.
class PhotoScreening < ApplicationRecord
  STATUSES = %w[safe flagged failed].freeze

  belongs_to :blob, class_name: 'ActiveStorage::Blob'

  validates :status, inclusion: { in: STATUSES }

  scope :failed, -> { where(status: 'failed') }

  class << self
    # The verdict of a completed analysis. Replaces an earlier `failed`.
    def record_verdict(blob_id, safe:)
      unless_file_gone do
        upsert({ blob_id: blob_id, status: safe ? 'safe' : 'flagged' }, unique_by: :blob_id) # rubocop:disable Rails/SkipsModelValidations
      end
    end

    # One more job gave up on this file. Never overwrites a verdict.
    def record_failure(blob_id)
      return if blob_id.nil?

      unless_file_gone do
        connection.exec_update(sanitize_sql([<<~SQL.squish, { blob_id: blob_id, now: Time.current }]))
          INSERT INTO photo_screenings (blob_id, status, attempts, created_at, updated_at)
          VALUES (:blob_id, 'failed', 1, :now, :now)
          ON CONFLICT (blob_id) DO UPDATE
            SET attempts = photo_screenings.attempts + 1, updated_at = EXCLUDED.updated_at
            WHERE photo_screenings.status = 'failed'
        SQL
      end
    end

    private

    # The file can be deleted while its job is still running; there is then
    # nothing left to remember. The savepoint keeps a caller's transaction
    # usable after the refused insert.
    def unless_file_gone(&)
      transaction(requires_new: true, &)
    rescue ActiveRecord::InvalidForeignKey
      nil
    end
  end
end
