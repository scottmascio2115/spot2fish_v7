# frozen_string_literal: true

module Admin
  # Moderation queue for flagged content. Inherits the admin auth gate from
  # Admin::BaseController; each row is a reported Post/Spot/Catch/Comment/Trophy
  # with its pending reports.
  class ReportsController < BaseController
    REPORTABLE_TYPES = %w[Post Spot Catch Comment Trophy].freeze

    def index
      @reported_items = Report.pending
                              .includes(:reportable, :user)
                              .group_by(&:reportable)
                              .reject { |reportable, _| reportable.nil? }
    end

    # "Allow" — the content is fine; dismiss its pending reports so it reappears.
    def allow
      reportable.reports.pending.update_all(status: Report.statuses[:dismissed])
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
