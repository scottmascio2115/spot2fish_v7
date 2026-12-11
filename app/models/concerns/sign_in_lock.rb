# frozen_string_literal: true

# Narrows Devise :lockable to what it is for here: slowing password guessing.
#
# Stock Lockable treats a locked account as inactive. Devise checks "is this
# account active?" on every request, so stock behaviour signs a locked account
# out of every browser and the iOS app, and anyone who knows an email address
# could do that to its owner with ten wrong passwords. Here a lock only refuses
# *new password sign-ins* while it lasts:
#
#   * Sessions that are already signed in carry on (#active_for_authentication?).
#   * The remember-me cookie still signs its owner back in, which is how the
#     iOS app and a restarted browser resume (#valid_for_authentication?). That
#     cookie is signed and unguessable; no password is being tried.
#   * Completing a password reset from the emailed link lifts the lock: it
#     proves control of the mailbox, and it is the locked-out owner's way back
#     in without waiting (#reset_password).
#
# A submitted password is still refused for a locked account, right or wrong,
# by Lockable#valid_for_authentication?, which this leaves untouched.
#
# Include after the `devise` call so these sit above Lockable.
module SignInLock
  extend ActiveSupport::Concern

  # Active/inactive as decided by everything except the lock (confirmation etc).
  def active_for_authentication?
    beyond_lockable(:active_for_authentication?).call
  end

  # The reason an account is inactive, never "locked": the lock is not one.
  def inactive_message
    beyond_lockable(:inactive_message).call
  end

  # Devise's password strategy passes a block that checks the password; the
  # remember-me strategy passes none. Only the former is subject to the lock.
  def valid_for_authentication?(&)
    return super if block_given?

    beyond_lockable(:valid_for_authentication?).call
  end

  def reset_password(*)
    super.tap { |saved| unlock_access! if saved && locked_at? }
  end

  private

  # The implementation of +name+ that Lockable's own override wraps.
  def beyond_lockable(name)
    implementation = method(name)
    implementation = implementation.super_method until implementation.owner == Devise::Models::Lockable
    implementation.super_method
  end
end
