# frozen_string_literal: true

# Sends the feature-announcement email to a single member. Enqueued one-per-user
# by the `email:feature_announcement` rake task.
#
# Idempotent: the send is "claimed" with an atomic NULL -> now update on
# users.feature_announcement_sent_at, and only the claim that wins delivers. So a
# re-run of the rake task (e.g. after a mid-batch error) or a duplicate enqueue
# can never send the same member the announcement twice. A delivery failure
# releases the claim so that member — and only that member — can be retried on a
# later run; everyone already delivered keeps their timestamp and is never re-sent.
class FeatureAnnouncementJob
  include SuckerPunch::Job

  def perform(user_id)
    user = User.find_by(id: user_id)
    return unless user&.email_enrolled? && user.email.present?
    return unless claim_send(user) # already sent (or being sent) — nothing to do

    deliver(user)
  end

  private

  # Atomically flip the sent timestamp from NULL -> now; true only for the claim
  # that wins, so duplicate enqueues / re-runs can't both deliver.
  def claim_send(user)
    User.where(id: user.id, feature_announcement_sent_at: nil)
        .update_all(feature_announcement_sent_at: Time.current)
        .positive?
  end

  def deliver(user)
    FeatureAnnouncementMailer.announce(user.id).deliver_now
  rescue StandardError
    # Release the claim so this member — and only this member — can be retried.
    User.where(id: user.id).update_all(feature_announcement_sent_at: nil)
    raise
  end
end
