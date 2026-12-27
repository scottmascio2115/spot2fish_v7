# frozen_string_literal: true

module Admin
  # Deliberately raises so an admin can confirm errors reach Sentry
  # (GET /admin/sentry_test). Admin::BaseController's gate keeps it from
  # everyone else, who could otherwise flood Sentry with errors on demand.
  # Runbooks and alert rules match on the message: keep it as it is.
  class SentryTestsController < BaseController
    def show
      raise 'This is a test error for Sentry.'
    end
  end
end
