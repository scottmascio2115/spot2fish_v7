# frozen_string_literal: true

# Tells an angler their Trophy Case record was beaten by another angler's
# catch, at most once a day. Queued by TrophyBeatenNotice, DELAY after the
# winning save commits, so ModeratePhotoJob has screened the new photo first.
#
# By the time it runs the record may no longer stand, so it re-checks: the
# trophy is still there and visible (not under review, its catch public and
# not reported), the previous holder's catch still exists, the holder is
# another angler whose measurement beats it, no block stands between them and
# the trophy_beaten_notice flag is on for the previous holder. Then it claims
# the cap, users.trophy_beaten_notified_at, with one conditional UPDATE: one
# row updated means deliver, none means a notice went out in the last 24 hours
# (or a concurrent job just claimed it) and this one is dropped, not deferred.
#
# Then it delivers: the email (S2F-033) unless the holder opted out of
# trophy_beaten notices or all email, then the push (S2F-034), which only the
# trophy_beaten opt-out stops. Both channels share the one daily cap. A
# trophy_beaten opt-out is checked before the claim (it stops every channel,
# so it does not use the day's cap); all email off is checked after it, since
# the push still goes out.
#
# Arguments are ids only. It loads no spot and logs nothing about either
# angler: one line with the trophy id and a status word. Delivery may send, so
# it is never retried or recovered after a killed worker (ApplicationJob drops
# and reports any error).
class TrophyBeatenNoticeJob < ApplicationJob
  queue_as :default

  DELAY = 15.minutes
  CAP = 24.hours
  EMAIL_TYPE = 'trophy_beaten'
  PUSH_TITLE = 'Your record was beaten'
  PUSH_URL = '/trophies' # relative: the iOS shell resolves it against its base URL

  def perform(trophy_id, previous_catch_id)
    trophy = Trophy.visible.find_by(id: trophy_id)
    previous_catch = Catch.find_by(id: previous_catch_id)
    return unless trophy && previous_catch && record_stands?(trophy, previous_catch)

    recipient = previous_catch.user
    return unless FeatureFlag.enabled?(TrophyBeatenNotice::FLAG, recipient)
    # Opting out of this type stops every channel, so it leaves the cap
    # unclaimed. All email off (email_enrolled false) only stops the email.
    return if recipient.email_opt_outs.include?(EMAIL_TYPE)
    return unless cap_claimed?(recipient)

    deliver(recipient, trophy, previous_catch)
  end

  private

  def record_stands?(trophy, previous_catch)
    holder = trophy.catch
    previous_value = previous_catch.public_send(trophy.category)
    holder.user_id != previous_catch.user_id &&
      !previous_value.nil? && trophy.value > previous_value &&
      !Block.between?(previous_catch.user, holder.user)
  end

  # Claims the cap (writes the timestamp) and answers whether this job got it.
  def cap_claimed?(recipient)
    User.where(id: recipient.id)
        .where('trophy_beaten_notified_at IS NULL OR trophy_beaten_notified_at <= ?', CAP.ago)
        .update_all(trophy_beaten_notified_at: Time.current) == 1
  end

  def deliver(recipient, trophy, previous_catch)
    deliver_email(recipient, trophy, previous_catch)
    deliver_push(recipient, trophy, previous_catch)
  end

  # deliver_later queues GlobalIDs, never the address. The log line carries
  # the trophy id and a status word only.
  def deliver_email(recipient, trophy, previous_catch)
    if recipient.email_type_enabled?(EMAIL_TYPE)
      TrophyBeatenMailer.record_beaten(recipient, trophy, previous_catch).deliver_later
      log(trophy, 'queued')
    else
      log(trophy, 'opted_out')
    end
  end

  # S2F-034: fired unconditionally (PushNotifier no-ops without a device).
  # All email off does not stop it; the trophy_beaten opt-out already did,
  # before the cap claim. The text names the species and measurement only:
  # no angler, no spot or place. SendPushNotificationJob's args are the user
  # id, title, body and url.
  def deliver_push(recipient, trophy, previous_catch)
    copy = TrophyBeatenNotice::Copy.new(trophy, previous_catch)
    PushNotifier.notify(recipient,
                        title: PUSH_TITLE,
                        body: "A #{copy.new_measure} #{copy.species} now holds your #{copy.trophy_title} trophy.",
                        url: PUSH_URL)
  end

  def log(trophy, outcome)
    Rails.logger.info({ event: 'trophy_beaten_notice', trophy_id: trophy.id, channel: 'email', outcome: outcome })
  end
end
