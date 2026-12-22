# frozen_string_literal: true

# Removes the GPS position from one stored photo whose upload-time scrub
# failed. UploadedImage lets such an upload through (losing the angler's
# photo would be worse) and enqueues this job once Active Storage has stored
# the file, so the exact location is served for seconds, not until someone
# runs `rake photos:scrub_locations`.
#
# The work is StoredPhotoLocationScrub.scrub_blob: same key, new checksum,
# variants made from the old bytes discarded. It only rewrites the file when
# the scrubbed bytes differ, so a re-run (a retry, or a recovered job after the
# worker died) rewrites nothing, and any error is safe to retry. Every run
# still repairs the checksum and discards the variants (`repair: true`), so a
# retry after a run that failed between the rewrite and its clean-up finishes
# that clean-up.
#
# A request that read the old bytes just before the rewrite can record its
# variant just after the discard. So a successful run also queues
# DiscardPhotoVariantsJob a minute later, which discards that blob's variants
# again and does not touch the file.
#
# The photo and its record are never deleted. When the attempts are used up
# the blob id is reported to Sentry (docs/operations.md): never the filename,
# the bytes or a coordinate.
class ScrubPhotoLocationJob < ApplicationJob
  queue_as :default
  self.recover_after_process_death = true

  ATTEMPTS = 5
  # Long enough for a variant being made from the old bytes when the file was
  # rewritten to have been recorded.
  VARIANT_RECHECK_WAIT = 1.minute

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

    StoredPhotoLocationScrub.scrub_blob(blob, repair: true)
    DiscardPhotoVariantsJob.set(wait: VARIANT_RECHECK_WAIT).perform_later(blob.id)
  end
end
