# frozen_string_literal: true

module Admin
  # Moderation queue for flagged content. Inherits the admin auth gate from
  # Admin::BaseController; each row is a reported Post/Spot/Catch/Comment/Trophy/
  # SpotReport (bite report) with its pending reports.
  class ReportsController < BaseController
    REPORTABLE_TYPES = %w[Post Spot Catch Comment Trophy SpotReport].freeze

    def index
      reports = Report.pending.includes(:reportable).to_a
      @reported_items = reports.group_by(&:reportable)
                               .reject { |reportable, _| reportable.nil? }
      # Authors, suspension state, reporters and preview records for the whole
      # queue in a fixed number of queries (ReportsHelper reads it).
      @report_queue = ReportQueuePreload.new(reports)
    end

    # "Allow" — the content is fine; dismiss its pending reports so it reappears.
    def allow
      record = reportable
      record.reports.pending.update_all(status: Report.statuses[:dismissed])
      # update_all skips Report's callbacks: a cleared catch competes for its
      # species' trophies again.
      Report.review_changed(record)
      redirect_to admin_reports_path, notice: 'Content approved and restored to feeds.'
    end

    # "Delete" — remove the content (cascades its reports, likes, comments).
    def remove
      record = reportable
      # A trophy is derived from its catch; plain destroy would be re-awarded.
      record.is_a?(Trophy) ? record.revoke! : record.destroy
      redirect_to admin_reports_path, notice: 'Content deleted.'
    end

    private

    def reportable
      type = params[:reportable_type]
      raise ActiveRecord::RecordNotFound unless REPORTABLE_TYPES.include?(type)

      type.constantize.find(params[:reportable_id])
    end
  end
end
