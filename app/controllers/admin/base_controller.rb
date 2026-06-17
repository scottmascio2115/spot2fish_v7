# frozen_string_literal: true

module Admin
  # Shared base for every admin surface: enforces the admin auth gate and the
  # dashboard chrome (sidebar layout). All admin controllers inherit from this.
  class BaseController < ApplicationController
    before_action :authenticate_user!
    before_action :ensure_eula!
    before_action :authorize_admin!
    before_action :set_sidebar_counts

    layout 'admin'

    private

    def authorize_admin!
      return if current_user&.admin?

      redirect_to(root_path, alert: 'Admin: Access Denied')
    end

    # Surfaced as a badge on the sidebar's "Reported Content" link.
    def set_sidebar_counts
      @admin_pending_reports = Report.pending.count
    end
  end
end
