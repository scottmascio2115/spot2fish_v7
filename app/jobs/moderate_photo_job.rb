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
# If moderation isn't configured, or Azure cannot give a verdict, the upload is
# left visible but never marked safe: it has no verdict, only a `failed`
# PhotoScreening. An Azure error that may pass (429, 5xx, a malformed answer),
# a network failure, or a photo whose file can't yet be read from storage is
# retried a few times first, so a brief outage no longer means the photo is
# never screened. An answer retrying cannot change (any other 4xx from Azure,
# or a file ImageMagick cannot read, ContentModerationService::PermanentError)
# is recorded at once, with one Azure call at most. Either way it is never
# silent: an unscreened photo is always reported to Sentry, saying which photo
# it was so it can be checked by hand, and a permanent failure also carries
# Azure's status, error code and message (never the image).
#
# Safe to run twice: the auto-filed Report is find-or-create on a unique (user,
# reportable) key, the author is only notified when that report is new, and a
# purged avatar is no longer attached on the next run. (Every retried error is
# raised by the download or the Azure call, before any of that has happened.)
#
# Every run that reaches a stored file leaves a PhotoScreening row behind: the
# verdict, or `failed` once the attempts are used up. A photo without a verdict
# is what PhotoModerationSweep looks for, so a job that failed or never ran is
# found and run again.
class ModeratePhotoJob < ApplicationJob
  queue_as :default
  self.recover_after_process_death = true

  # ContentModerationService::Error covers 429/5xx and malformed responses (its
  # PermanentError subclass is handled below, without retries);
  # then the network failures HTTParty lets through (timeouts, DNS, resets).
  # ActiveStorage::FileNotFoundError: the attachment exists but its file isn't
  # in storage. PhotoModeratable only enqueues once the upload has finished, so
  # this should not happen; if it does, the file may still be on its way.
  TRANSIENT_ERRORS = [
    ContentModerationService::Error, Timeout::Error, SocketError, SystemCallError, OpenSSL::SSL::SSLError,
    ActiveStorage::FileNotFoundError
  ].freeze
  ATTEMPTS = 5

  # Waits roughly 3s, 18s, 83s, then 4 minutes between the five attempts.
  retry_on(*TRANSIENT_ERRORS, wait: :polynomially_longer, attempts: ATTEMPTS) do |job, error|
    # Never block an upload on a moderation outage, and never mark it safe:
    # the photo is recorded as not screened, so PhotoModerationSweep tries it
    # again later.
    record_type, record_id, attachment_name = job.arguments
    PhotoScreening.record_failure(job.screening_blob_id)
    Sentry.capture_exception(error, extra: { unscreened_photo: "#{record_type}##{record_id} #{attachment_name}" })
  end

  # Declared after retry_on: Active Job tries the most recently declared
  # handler first, so this subclass of ContentModerationService::Error is
  # recorded once instead of retried.
  discard_on ContentModerationService::PermanentError do |job, error|
    record_type, record_id, attachment_name = job.arguments
    PhotoScreening.record_failure(job.screening_blob_id)
    Rails.logger.warn("[moderation] photo not screened: status=#{error.status} code=#{error.azure_code} " \
                      "message=#{error.azure_message}")
    Sentry.capture_exception(error, extra: { unscreened_photo: "#{record_type}##{record_id} #{attachment_name}",
                                             azure_status: error.status, azure_code: error.azure_code,
                                             azure_message: error.azure_message })
  end

  # The record was removed before moderation ran -- nothing to do.
  discard_on ActiveRecord::RecordNotFound

  def perform(record_type, record_id, attachment_name)
    return unless ContentModerationService.enabled?

    record = record_type.constantize.find(record_id)
    attachment = record.public_send(attachment_name)
    return unless attachment.attached?

    @screening_blob_id = attachment.blob.id
    result = ContentModerationService.new.analyze_image(attachment.download)
    handle_unsafe(record, attachment_name, result) unless result.safe?
    PhotoScreening.record_verdict(@screening_blob_id, safe: result.safe?)
  end

  # The stored file this run was screening, once it is known.
  attr_reader :screening_blob_id

  # Any other error drops the job (ApplicationJob); the photo still has no
  # verdict, and that must count as an attempt or the sweep would retry a
  # photo that can never be screened for ever.
  def report_dropped(error)
    super
    PhotoScreening.record_failure(screening_blob_id)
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
