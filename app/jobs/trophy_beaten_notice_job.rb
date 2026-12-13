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
# Arguments are ids only. It loads no spot and logs nothing about either
# angler. Delivery may send, so it is never retried or recovered after a
# killed worker (ApplicationJob drops and reports any error).
class TrophyBeatenNoticeJob < ApplicationJob
  queue_as :default

  DELAY = 15.minutes
  CAP = 24.hours

  def perform(trophy_id, previous_catch_id)
    trophy = Trophy.visible.find_by(id: trophy_id)
    previous_catch = Catch.find_by(id: previous_catch_id)
    return unless trophy && previous_catch && record_stands?(trophy, previous_catch)

    recipient = previous_catch.user
    return unless FeatureFlag.enabled?(TrophyBeatenNotice::FLAG, recipient)
    # S2F-033's opt-out check goes here, before the claim.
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

  # The email (S2F-033) and push (S2F-034) go here.
  def deliver(_recipient, _trophy, _previous_catch); end
end
