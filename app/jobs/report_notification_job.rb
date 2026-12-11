# frozen_string_literal: true

# Emails the author of reported content that it's under review. Enqueued from
# ReportsController the first time the content enters the review queue.
#
# Sends an email, so it is never retried automatically (a second run would send
# a second email); a delivery failure is kept as a failed execution.
class ReportNotificationJob < ApplicationJob
  queue_as :default

  def perform(reportable_type, reportable_id)
    ReportMailer.content_under_review(reportable_type, reportable_id).deliver_now
  rescue ActiveRecord::RecordNotFound
    # The content was removed before the notice went out — nothing to send.
    nil
  end
end
