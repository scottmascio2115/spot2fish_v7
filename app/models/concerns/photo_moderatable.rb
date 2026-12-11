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

    # ActiveStorage populates `attachment_changes` during save and clears it on
    # commit, so we capture the intent in after_save and enqueue in after_commit
    # (once the blob is durably persisted and has an id to download).
    after_save :capture_photo_moderation_change
    after_commit :enqueue_photo_moderation, on: %i[create update]
  end

  class_methods do
    def moderates_photo(attachment_name)
      self.moderated_attachment = attachment_name.to_s
    end
  end

  private

  def capture_photo_moderation_change
    @photo_moderation_pending =
      !skip_photo_moderation && attachment_changes.key?(moderated_attachment)
  end

  def enqueue_photo_moderation
    return unless @photo_moderation_pending

    @photo_moderation_pending = false
    return unless ContentModerationService.enabled?

    ModeratePhotoJob.perform_later(self.class.name, id, moderated_attachment)
  end
end
