# frozen_string_literal: true

# Report offensive/inappropriate feed content. Reports are polymorphic over
# Post, Spot, Catch, Comment, Trophy and SpotReport (bite reports) and are
# reviewed by admins.
class ReportsController < ApplicationController
  REPORTABLE_TYPES = %w[Post Spot Catch Comment Trophy SpotReport].freeze
  # Author-owned content we email the creator about (Trophies are auto-awarded,
  # not authored, so they're excluded).
  NOTIFIABLE_TYPES = %w[Post Spot Catch Comment SpotReport].freeze
  # New reports one account may file in a rolling day. A report hides its
  # target at once and, a few items later, stops the author posting until an
  # admin has looked, so an account that could file without limit could empty
  # the feed or silence anyone it chose. Far above what flagging the odd bad
  # post takes; reporting something you have already reported never counts.
  DAILY_REPORT_LIMIT = 20
  MAX_REASON_LENGTH = 500

  def create
    @reportable = find_reportable(params[:reportable_type], params[:reportable_id])
    return refuse_over_limit if over_daily_limit?(@reportable)

    notify_author(@reportable) if file_report(@reportable)
    respond
  end

  private

  def over_daily_limit?(reportable)
    return false if current_user.admin?
    return false if current_user.reports.exists?(reportable: reportable)

    current_user.reports.where(created_at: 1.day.ago..).count >= DAILY_REPORT_LIMIT
  end

  def refuse_over_limit
    message = "You've reported a lot of content today. Please try again tomorrow."
    respond_to do |format|
      format.turbo_stream do
        flash.now[:alert] = message
        render turbo_stream: turbo_stream.prepend('flash', partial: 'layouts/flash_messages'),
               status: :too_many_requests
      end
      format.html { redirect_back_or_to feed_path, alert: message }
    end
  end

  # Files this user's report. Returns true only when it's the report that first
  # put the content into review, so the author is notified exactly once.
  def file_report(reportable)
    already_under_review = reportable.under_review?
    report = current_user.reports.find_or_create_by(reportable: reportable) do |new_report|
      new_report.reason = params[:reason].to_s.truncate(MAX_REASON_LENGTH).presence
    end
    report.previously_new_record? && !already_under_review
  end

  # Email the author the first time their content enters review — never on repeat
  # reports, and never when someone flags their own content.
  def notify_author(reportable)
    return unless NOTIFIABLE_TYPES.include?(reportable.class.name)

    author = reportable.content_author
    return if author.nil? || author == current_user

    ReportNotificationJob.perform_later(reportable.class.name, reportable.id)
  end

  def respond
    respond_to do |format|
      format.turbo_stream
      format.html do
        redirect_back_or_to(feed_path, notice: 'Thanks — this content has been reported for review.')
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
