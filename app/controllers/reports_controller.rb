# frozen_string_literal: true

# Report offensive/inappropriate feed content. Reports are polymorphic over
# Post, Spot, Catch, Comment and Trophy and are reviewed by admins.
class ReportsController < ApplicationController
  REPORTABLE_TYPES = %w[Post Spot Catch Comment Trophy].freeze
  # Author-owned content we email the creator about (Trophies are auto-awarded,
  # not authored, so they're excluded).
  NOTIFIABLE_TYPES = %w[Post Spot Catch Comment].freeze

  def create
    @reportable = find_reportable(params[:reportable_type], params[:reportable_id])
    notify_author(@reportable) if file_report(@reportable)
    respond
  end

  private

  # Files this user's report. Returns true only when it's the report that first
  # put the content into review, so the author is notified exactly once.
  def file_report(reportable)
    already_under_review = reportable.under_review?
    report = current_user.reports.find_or_create_by(reportable: reportable) do |new_report|
      new_report.reason = params[:reason].presence
    end
    report.previously_new_record? && !already_under_review
  end

  # Email the author the first time their content enters review — never on repeat
  # reports, and never when someone flags their own content.
  def notify_author(reportable)
    return unless NOTIFIABLE_TYPES.include?(reportable.class.name)

    author = reportable.content_author
    return if author.nil? || author == current_user

    ReportNotificationJob.perform_async(reportable.class.name, reportable.id)
  end

  def respond
    respond_to do |format|
      format.turbo_stream
      format.html do
        redirect_back fallback_location: feed_path,
                      notice: 'Thanks — this content has been reported for review.'
      end
    end
  end

  def find_reportable(type, id)
    raise ActiveRecord::RecordNotFound unless REPORTABLE_TYPES.include?(type)

    record = type.constantize.find(id)
    # You can only report what you can see. Otherwise anyone could flag (and so
    # auto-hide, and trigger the "under review" email for) another angler's
    # private spots and catches by guessing ids.
    raise ActiveRecord::RecordNotFound if record.respond_to?(:viewable_by?) && !record.viewable_by?(current_user)

    record
  end
end
