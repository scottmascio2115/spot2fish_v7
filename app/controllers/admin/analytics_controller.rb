# frozen_string_literal: true

module Admin
  # The four effectiveness/usage analytics surfaces. Each action loads the
  # relevant slice of AdminMetrics; all charting lives in the views.
  class AnalyticsController < BaseController
    before_action :set_metrics

    def ai_usage; end

    def engagement; end

    def funnel; end

    def growth; end

    private

    def set_metrics
      @metrics = AdminMetrics.new
    end
  end
end
