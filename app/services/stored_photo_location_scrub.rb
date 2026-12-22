# frozen_string_literal: true

# Removes the GPS position from photos that were stored before uploads were
# scrubbed on the way in (UploadedImage). Run by `rake photos:scrub_locations`.
# `scrub_blob` does the same for one stored file; ScrubPhotoLocationJob uses it
# when an upload's own scrub failed.
#
# For every post photo, catch photo and avatar: download the file, run it
# through PhotoLocationScrubber and, only when that changed something, write
# the result back under the same storage key with its new checksum. The file
# keeps its length, name, type and URL. Variants made from the old bytes
# (HEIC photos are shown as a JPEG variant) are discarded so they are rebuilt
# from the scrubbed file on next view.
#
# Idempotent: a scrubbed file has nothing left to remove, so a second run
# rewrites nothing. One unreadable file is reported and skipped; it does not
# stop the run.
class StoredPhotoLocationScrub
  ATTACHMENTS = { 'Post' => 'photo', 'Catch' => 'photo', 'User' => 'avatar' }.freeze

  Result = Struct.new(:checked, :scrubbed, :failed)

  def self.call(&)
    new.call(&)
  end

  # Rewrites one stored file when it carries a position, under the same key
  # with its new checksum, and discards its variants. Returns :scrubbed or
  # :unchanged; raises when the file cannot be read or written.
  def self.scrub_blob(blob)
    original = blob.download
    scrubbed = PhotoLocationScrubber.scrub(original)
    return :unchanged if scrubbed.equal?(original)

    checksum = Digest::MD5.base64digest(scrubbed)
    blob.service.upload(blob.key, StringIO.new(scrubbed), checksum: checksum, content_type: blob.content_type)
    blob.update_columns(checksum: checksum)
    blob.variant_records.each(&:destroy)
    :scrubbed
  end

  def call(&)
    result = Result.new(0, 0, 0)
    blobs.find_each { |blob| tally(result, blob, &) }
    result
  end

  private

  def blobs
    conditions = ATTACHMENTS.map do |record_type, name|
      ActiveStorage::Attachment.where(record_type: record_type, name: name)
    end
    ActiveStorage::Blob.where(id: conditions.reduce(:or).select(:blob_id))
                       .where(byte_size: ..PhotoLocationScrubber::MAX_BYTES)
  end

  def tally(result, blob)
    result.checked += 1
    return unless self.class.scrub_blob(blob) == :scrubbed

    result.scrubbed += 1
    yield "scrubbed blob #{blob.id}" if block_given?
  rescue StandardError => e
    result.failed += 1
    Sentry.capture_exception(e, extra: { blob_id: blob.id })
    yield "FAILED blob #{blob.id}: #{e.class}" if block_given?
  end
end
