# frozen_string_literal: true

module Users
  # "Forgot your password?" and the reset form its email links to.
  class PasswordsController < Devise::PasswordsController
    include NativeFormCsrf

    # Asking for the reset email from the iOS app (see NativeFormCsrf).
    skip_csrf_for_native :create

    # A completed reset proves the angler reads the account's mailbox, which is
    # all confirmation proves. Confirm an unconfirmed account here so the
    # reset signs them in: otherwise someone whose confirmation email never
    # arrived resets their password and is still turned away at sign-in.
    def update
      super do |user|
        user.confirm if user.errors.empty? && !user.confirmed?
      end
    end
  end
end
