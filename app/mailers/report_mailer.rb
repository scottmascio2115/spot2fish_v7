# frozen_string_literal: true

# Notifies the author of reported content that it's under review (and hidden from
# public view) while an admin checks it, and that repeated violations can lead to
# account suspension. Fired from ReportsController the first time a piece of
# content enters the review queue, via ReportNotificationJob.
class ReportMailer < ApplicationMailer
  # Human label per reportable type for the subject/body copy.
  CONTENT_LABELS = {
    'Post' => 'post', 'Spot' => 'spot', 'Catch' => 'catch', 'Comment' => 'comment', 'SpotReport' => 'bite report'
  }.freeze

  def content_under_review(reportable_type, reportable_id)
    reportable = reportable_type.constantize.find(reportable_id)
    @recipient = reportable.content_author
    return if @recipient.nil?

    @content_label = CONTENT_LABELS.fetch(reportable_type, 'content')
    unsubscribable(@recipient)
    mail(to: @recipient.email, subject: "Your #{@content_label} on Spot2Fish is under review")
  end
end
