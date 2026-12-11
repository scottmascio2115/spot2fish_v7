# frozen_string_literal: true

# Emails the author of reported content that it's under review. Enqueued from
# ReportsController the first time the content enters the review queue.
#
# Sends an email, so it only retries errors that mean nothing was sent (a retry
# after a half-finished delivery would send a second email); any other failure
# is reported to Sentry and dropped -- see ApplicationJob.
class ReportNotificationJob < ApplicationJob
  queue_as :default
  retry_transient(*MAIL_TRANSIENT_ERRORS)

  def perform(reportable_type, reportable_id)
    ReportMailer.content_under_review(reportable_type, reportable_id).deliver_now
  rescue ActiveRecord::RecordNotFound
    # The content was removed before the notice went out — nothing to send.
    nil
  end
end
