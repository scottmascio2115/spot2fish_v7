# frozen_string_literal: true

# Enqueues background safety moderation for a record's image attachment whenever
# a *new* file is uploaded. Editing other fields (e.g. a post's body) doesn't
# re-moderate an unchanged photo, because we only act when ActiveStorage reports
# a pending change for the moderated attachment.
#
# Usage:
#   class Post < ApplicationRecord
#     include PhotoModeratable
#     moderates_photo :photo
#   end
#
# See ModeratePhotoJob for what happens to a photo that fails moderation.
module PhotoModeratable
  extend ActiveSupport::Concern

  included do
    class_attribute :moderated_attachment, instance_writer: false

    # Trusted seeding paths (e.g. StarterFeed::Backfill attaching official persona
    # avatars) set this to skip moderation for house assets we already vouch for.
    attr_accessor :skip_photo_moderation

    # The job downloads the photo, so it must not be enqueued until Active
    # Storage has uploaded the file -- which `has_one_attached` does from an
    # `after_commit` on this record. A second `after_commit` here would run
    # before or after that one depending on where the model declares it and on
    # `run_after_transaction_callbacks_in_order_defined`, and when it ran first
    # the in-process job hit a missing file and the photo was never screened.
    #
    # So we enqueue from a callback on the *transaction* instead. Rails runs
    # every record's after_commit callbacks (the upload among them) before any
    # transaction-level callback, whatever the declaration order, and drops the
    # callback if the transaction rolls back.
    after_save :schedule_photo_moderation
  end

  class_methods do
    def moderates_photo(attachment_name)
      self.moderated_attachment = attachment_name.to_s
    end
  end

  private

  # ActiveStorage keeps the pending change in `attachment_changes` from the
  # assignment until its upload at commit, so this is true for every save in the
  # transaction that carries a new file; the flag makes those enqueue once.
  def schedule_photo_moderation
    @photo_moderation_pending =
      !skip_photo_moderation && attachment_changes.key?(moderated_attachment)
    return unless @photo_moderation_pending

    self.class.current_transaction.after_commit { enqueue_photo_moderation }
  end

  def enqueue_photo_moderation
    return unless @photo_moderation_pending

    @photo_moderation_pending = false
    return unless ContentModerationService.enabled?

    ModeratePhotoJob.perform_async(self.class.name, id, moderated_attachment)
  end
end
