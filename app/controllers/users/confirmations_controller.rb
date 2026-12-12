# frozen_string_literal: true

module Users
  # "Didn't receive confirmation instructions?" and the link in that email.
  class ConfirmationsController < Devise::ConfirmationsController
    include NativeFormCsrf

    # Asking for the confirmation email again from the iOS app (see NativeFormCsrf).
    skip_csrf_for_native :create
  end
end
