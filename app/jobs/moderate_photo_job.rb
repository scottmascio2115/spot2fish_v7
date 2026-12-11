# frozen_string_literal: true

# Moderates a freshly-uploaded photo for offensive content in the background, so
# the upload itself stays fast and never depends on an external API. Enqueued by
# PhotoModeratable after a new attachment is committed.
#
# On a failure it reuses the existing auto-hide machinery rather than inventing
# new hiding logic:
#   * Reportable records (Post, Catch) get a system-filed Report, which flips
#     `under_review?` and drops them out of the `not_under_review` feed scope and
#     into the Admin::ReportsController queue for human review.
#   * User avatars (not Reportable) are purged, so `avatar_tag` falls back to the
#     default silhouette.
#
# Fails open: if moderation isn't configured or Azure errors, the upload is left
# untouched (mirrors TurnstileVerifier / docs/azure_cost_controls.md). The same
# goes for a photo whose file can't be read from storage, but never silently:
# an unscreened photo is always reported to Sentry.
class ModeratePhotoJob
  include SuckerPunch::Job

  # One line over only for the rescues, each a distinct, documented outcome.
  def perform(record_type, record_id, attachment_name) # rubocop:disable Metrics/MethodLength
    return unless ContentModerationService.enabled?

    record = record_type.constantize.find(record_id)
    attachment = record.public_send(attachment_name)
    return unless attachment.attached?

    result = ContentModerationService.new.analyze_image(attachment.download)
    handle_unsafe(record, attachment_name, result) unless result.safe?
  rescue ActiveRecord::RecordNotFound
    # The record (or its photo) was removed before moderation ran — nothing to do.
    nil
  rescue ContentModerationService::Error => e
    # Fail open: never block an upload on a moderation outage.
    Sentry.capture_exception(e)
  rescue ActiveStorage::FileNotFoundError => e
    report_unscreened(e, "#{record_type}##{record_id} #{attachment_name}")
  end

  private

  # The attachment exists but its file isn't in storage, so this photo was NOT
  # screened. PhotoModeratable only enqueues once the upload has finished, so
  # this should not happen; if it does, treat it like an outage (leave the
  # upload alone) and say which photo it was so it can be checked by hand.
  def report_unscreened(error, photo)
    Sentry.capture_exception(error, extra: { unscreened_photo: photo })
  end

  def handle_unsafe(record, attachment_name, result)
    if record.is_a?(Reportable)
      auto_report(record, result)
    else
      # Avatars and any other non-reportable attachment: pull the image.
      record.public_send(attachment_name).purge_later
      Sentry.capture_message(
        "Auto-purged unsafe #{record.class.name}##{record.id} #{attachment_name}: #{result.summary}"
      )
      # Only Users (avatars) have an address to notify; other non-reportable
      # attachments are purged silently.
      AvatarModerationNotificationJob.perform_async(record.id) if record.is_a?(User)
    end
  end

  # Files a pending Report owned by a system reporter. The unique (user,
  # reportable) constraint makes this idempotent, so re-moderating the same photo
  # won't duplicate. Mirrors ReportsController#create's author notification.
  def auto_report(record, result)
    reporter = moderation_reporter
    return if reporter.nil?

    already_under_review = record.under_review?
    report = reporter.reports.find_or_create_by(reportable: record) do |new_report|
      new_report.reason = "Auto-flagged (image): #{result.summary}"
    end

    notify_author(record, reporter) if report.previously_new_record? && !already_under_review
  end

  def notify_author(record, reporter)
    return unless ReportsController::NOTIFIABLE_TYPES.include?(record.class.name)

    author = record.content_author
    return if author.nil? || author == reporter

    ReportNotificationJob.perform_async(record.class.name, record.id)
  end

  # The system user that owns auto-filed reports (Report#user_id is NOT NULL).
  # Falls back to the lowest-id admin; returns nil (skipping auto-report) if no
  # admin exists so a misconfigured app fails open rather than crashing.
  def moderation_reporter
    User.where(admin: true).order(:id).first
  end
end
