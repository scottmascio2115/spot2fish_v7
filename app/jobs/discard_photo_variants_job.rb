# frozen_string_literal: true

# The second, delayed variant discard after ScrubPhotoLocationJob re-scrubbed
# a photo. A request that read the unscrubbed bytes just before the rewrite
# can record its variant (a HEIC photo is shown as a JPEG variant) just after
# the job's own discard, and that variant would keep the GPS position. Queued
# a minute after the scrub, this discards that blob's variant records again,
# so they are rebuilt from the scrubbed file on next view.
#
# It never reads or rewrites the photo, and never deletes the photo or its
# record: only variant records, which are derived files. A blob that is gone
# has no variant records, so there is nothing to do. Idempotent, so it is
# safe to re-run after a killed worker; an error is retried a few times, then
# reported and dropped (ApplicationJob).
class DiscardPhotoVariantsJob < ApplicationJob
  queue_as :default
  self.recover_after_process_death = true

  # The dropped-job report leaves arguments out, so the log names the blob.
  retry_on(StandardError, wait: :polynomially_longer, attempts: 3) do |job, error|
    blob_id = job.arguments.first
    Rails.logger.error("[uploads] Variant re-discard gave up: blob=#{blob_id} job=#{job.job_id} #{error.class}")
    job.report_dropped(error)
  end

  def perform(blob_id)
    StoredPhotoLocationScrub.discard_variants(blob_id)
  end
end
