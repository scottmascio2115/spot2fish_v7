# frozen_string_literal: true

# For a model's photo or avatar attachment: what may be uploaded, and what is
# removed from it before it is stored.
#
#   class Catch < ApplicationRecord
#     include UploadedImage
#     has_one_attached :photo
#     accepts_image :photo
#   end
#
# On assignment, an uploaded file has the position it was taken at removed
# from its metadata (PhotoLocationScrubber), before Active Storage reads it,
# so what is stored and served never carried it. When that scrub fails the
# upload still goes ahead, and once the save has committed (so Active Storage
# has stored the file) ScrubPhotoLocationJob is enqueued to scrub the stored
# file instead.
#
# On validation, a newly assigned file must be one of ALLOWED_CONTENT_TYPES and
# at most MAX_BYTES. The type is the one Active Storage identified from the
# file's leading bytes (falling back to the declared type and the extension),
# so an HTML or SVG file renamed to .png is refused. A file that fails is
# dropped from the record, so re-rendering the form never touches it.
# Attachments already stored are not re-validated.
module UploadedImage
  extend ActiveSupport::Concern

  ALLOWED_CONTENT_TYPES = %w[image/jpeg image/png image/gif image/webp image/heic image/heif].freeze
  MAX_BYTES = PhotoLocationScrubber::MAX_BYTES

  included do
    # Set on a class once its re-scrub callback is registered, so a class that
    # accepts two images registers it once.
    class_attribute :location_rescrub_scheduled, instance_writer: false, default: false
  end

  class_methods do
    def accepts_image(name)
      name = name.to_s

      define_method("#{name}=") do |attachable|
        failed = UploadedImage.scrub_location(attachable) == :failed
        unscrubbed_attachment_names.delete(name)
        unscrubbed_attachment_names << name if failed
        super(attachable)
      end

      validate { validate_uploaded_image(name) }
      register_location_rescrub
    end

    private

    def register_location_rescrub
      return if location_rescrub_scheduled

      self.location_rescrub_scheduled = true
      after_save :schedule_location_rescrub
    end
  end

  # Scrubs a form upload in place. Anything else (a blob, a signed id, the
  # io/filename hash seeds use for house images) is left as it is. A failure
  # here is reported and the upload goes ahead: losing someone's photo to a
  # bug in metadata handling would be the worse outcome.
  def self.scrub_location(attachable)
    path = attachable.respond_to?(:tempfile) ? attachable.tempfile&.path : nil
    PhotoLocationScrubber.scrub_file!(path) if path
  rescue StandardError => e
    Rails.logger.error("[uploads] Location scrub failed: #{e.class}")
    Sentry.capture_exception(e)
    :failed
  end

  def self.problems_with(blob)
    problems = []
    problems << 'must be a JPEG, PNG, GIF, WebP or HEIC image' unless ALLOWED_CONTENT_TYPES.include?(blob.content_type)
    problems << "is too large (the limit is #{MAX_BYTES / 1.megabyte} MB)" if blob.byte_size.to_i > MAX_BYTES
    problems
  end

  private

  # Names of attachments assigned a file whose upload-time scrub failed.
  def unscrubbed_attachment_names
    @unscrubbed_attachment_names ||= []
  end

  # Same timing as PhotoModeratable#schedule_photo_moderation: Active Storage
  # uploads the file from the record's own after_commit, and a transaction
  # callback runs after all of those, so the job never looks for a file that
  # is not stored yet. A name only counts while its file is still a pending
  # change: a refused file has been dropped by validate_uploaded_image, and a
  # later save that does not touch the photo has none. Every save in the
  # transaction registers a callback; the first one to run enqueues.
  def schedule_location_rescrub
    @location_rescrub_pending = unscrubbed_attachment_names & attachment_changes.keys
    return if @location_rescrub_pending.empty?

    self.class.current_transaction.after_commit { enqueue_location_rescrub }
  end

  def enqueue_location_rescrub
    pending = @location_rescrub_pending
    @location_rescrub_pending = []
    @unscrubbed_attachment_names -= pending
    pending.each { |name| ScrubPhotoLocationJob.perform_later(public_send(name).blob.id) }
  end

  def validate_uploaded_image(name)
    blob = attachment_changes[name].try(:blob)
    problems = blob ? UploadedImage.problems_with(blob) : []
    return if problems.empty?

    problems.each { |problem| errors.add(name, problem) }
    attachment_changes.delete(name)
  end
end
