# frozen_string_literal: true

# Report offensive/inappropriate feed content. Reports are polymorphic over
# Post, Spot, Catch and Comment and are reviewed by admins.
class ReportsController < ApplicationController
  REPORTABLE_TYPES = %w[Post Spot Catch Comment].freeze

  def create
    @reportable = find_reportable(params[:reportable_type], params[:reportable_id])
    current_user.reports.find_or_create_by(reportable: @reportable) do |report|
      report.reason = params[:reason].presence
    end
    respond
  end

  private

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

    type.constantize.find(id)
  end
end
