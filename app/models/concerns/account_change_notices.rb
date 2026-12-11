# frozen_string_literal: true

# Delivery rules for Devise's two security notices: "your password was changed"
# (:password_change) and "your email address was changed" (:email_changed, sent
# to the address the account had before the change).
#
# Devise fires both from an after_update callback and delivers inline, i.e.
# inside the transaction that is saving the change. Left like that, an SMTP
# failure would raise out of the save and roll the password or email change
# back. So the notices are held until the change has committed, and a delivery
# failure is reported instead of raised: the change always stands, and nothing
# is mailed for a change that was rolled back.
#
# Who is told, and when:
#   * Any save through the model that changes the stored password or the email
#     of an existing account: the account page, a completed password reset, but
#     also a console or rake `update`. An operator changing a real person's
#     credentials is exactly what that person should hear about.
#   * Never on creation (sign-up, invites, seeds): the callbacks are update-only.
#   * Never for house accounts: `official` personas have made-up mailboxes and
#     the smoke-test account is a robot (same line User.marketing_recipients
#     draws; the founder is official but a real person, so is told).
#   * Silent paths for maintenance: `update_column(s)` / `update_all` skip
#     callbacks; `skip_password_change_notification!` and
#     `skip_email_changed_notification!` silence one save.
module AccountChangeNotices
  extend ActiveSupport::Concern

  NOTICES = %i[password_change email_changed].freeze

  included do
    after_commit :deliver_pending_account_change_notices
    after_rollback :discard_pending_account_change_notices
  end

  # False for accounts whose mailbox is not a person's.
  def account_change_notices_deliverable?
    return false if smoke_test?

    founder? || !official?
  end

  protected

  # Devise hook. Everything except the two notices keeps Devise's behaviour.
  def send_devise_notification(notification, *args)
    # A smoke-test account is a robot: nothing Devise mails (confirmation
    # instructions, password reset, the notices below) is ever sent to one.
    # The sign-up accounts the smoke suite creates use an address that cannot
    # receive mail; sending to it would only produce a bounce.
    return if smoke_test?
    return super unless NOTICES.include?(notification)

    pending_account_change_notices << [notification, args] if account_change_notices_deliverable?
  end

  private

  def pending_account_change_notices
    @pending_account_change_notices ||= []
  end

  def discard_pending_account_change_notices
    pending_account_change_notices.clear
  end

  def deliver_pending_account_change_notices
    notices = pending_account_change_notices.dup
    pending_account_change_notices.clear
    notices.each { |notification, args| deliver_account_change_notice(notification, args) }
  end

  def deliver_account_change_notice(notification, args)
    devise_mailer.send(notification, self, *args).deliver_now
  rescue StandardError => e
    Rails.logger.error("Account change notice #{notification} for user #{id} failed: #{e.class}")
    Sentry.capture_exception(e, extra: { notification: notification, user_id: id })
  end
end
