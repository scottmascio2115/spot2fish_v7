# frozen_string_literal: true

# Removes the GPS position from one stored photo whose upload-time scrub
# failed. UploadedImage lets such an upload through (losing the angler's
# photo would be worse) and enqueues this job once Active Storage has stored
# the file, so the exact location is served for seconds, not until someone
# runs `rake photos:scrub_locations`.
#
# The work is StoredPhotoLocationScrub.scrub_blob: same key, new checksum,
# variants made from the old bytes discarded. It only writes when the
# scrubbed bytes differ, so a re-run (a retry, or a recovered job after the
# worker died) rewrites nothing, and any error is safe to retry.
#
# The photo and its record are never deleted. When the attempts are used up
# the blob id is reported to Sentry (docs/operations.md): never the filename,
# the bytes or a coordinate.
class ScrubPhotoLocationJob < ApplicationJob
  queue_as :default
  self.recover_after_process_death = true

  ATTEMPTS = 5

  # Waits roughly 3s, 18s, 83s, then 4 minutes between the five attempts.
  retry_on(StandardError, wait: :polynomially_longer, attempts: ATTEMPTS) do |job, error|
    blob_id = job.arguments.first
    Rails.logger.error("[uploads] Location re-scrub gave up: blob=#{blob_id} #{error.class}")
    Sentry.capture_exception(error, extra: { unscrubbed_photo_blob_id: blob_id })
  end

  # The stored file is gone (the photo was replaced or its record deleted and
  # purged): there is nothing left to scrub. Declared after retry_on so it is
  # tried first.
  discard_on ActiveStorage::FileNotFoundError

  def perform(blob_id)
    blob = ActiveStorage::Blob.find_by(id: blob_id)
    return unless blob

    StoredPhotoLocationScrub.scrub_blob(blob)
  end
end
