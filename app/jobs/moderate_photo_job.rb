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
# untouched (mirrors TurnstileVerifier / docs/azure_cost_controls.md). An Azure
# error or network failure is retried a few times first, so a brief outage no
# longer means the photo is never screened; only once the attempts are used up
# is the error reported to Sentry and the upload left as it is.
#
# Safe to run twice: the auto-filed Report is find-or-create on a unique (user,
# reportable) key, the author is only notified when that report is new, and a
# purged avatar is no longer attached on the next run. (Every retried error is
# raised by the Azure call, before any of that has happened.)
class ModeratePhotoJob < ApplicationJob
  queue_as :default
  self.recover_after_process_death = true

  # ContentModerationService::Error covers non-2xx and malformed responses; the
  # rest are the network failures HTTParty lets through (timeouts, DNS, resets).
  TRANSIENT_ERRORS = [
    ContentModerationService::Error, Timeout::Error, SocketError, SystemCallError, OpenSSL::SSL::SSLError
  ].freeze
  ATTEMPTS = 5

  # Waits roughly 3s, 18s, 83s, then 4 minutes between the five attempts.
  retry_on(*TRANSIENT_ERRORS, wait: :polynomially_longer, attempts: ATTEMPTS) do |_job, error|
    # Fail open: never block an upload on a moderation outage.
    Sentry.capture_exception(error)
  end

  # The record (or its photo) was removed before moderation ran — nothing to do.
  discard_on ActiveRecord::RecordNotFound, ActiveStorage::FileNotFoundError

  def perform(record_type, record_id, attachment_name)
    return unless ContentModerationService.enabled?

    record = record_type.constantize.find(record_id)
    attachment = record.public_send(attachment_name)
    return unless attachment.attached?

    result = ContentModerationService.new.analyze_image(attachment.download)
    handle_unsafe(record, attachment_name, result) unless result.safe?
  end

  private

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
      AvatarModerationNotificationJob.perform_later(record.id) if record.is_a?(User)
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

    ReportNotificationJob.perform_later(record.class.name, record.id)
  end

  # The system user that owns auto-filed reports (Report#user_id is NOT NULL).
  # Falls back to the lowest-id admin; returns nil (skipping auto-report) if no
  # admin exists so a misconfigured app fails open rather than crashing.
  def moderation_reporter
    User.where(admin: true).order(:id).first
  end
end
