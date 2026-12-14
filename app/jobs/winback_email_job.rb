# frozen_string_literal: true

# Sends the "Your spots are waiting" recap (WinbackMailer) to the win-back
# audience (WinbackAudience), once a day from config/recurring.yml.
#
# Nothing goes out unless the winback_email flag is on for the recipient:
# FEATURE_WINBACK_EMAIL unset or off sends nothing (and runs no query), admins
# sends only to admins, pct:N to admins and that share of the audience, on to
# the whole audience. The first stage that reaches members needs Scott's OK
# (docs/feature_flags.yml, scott_approved_first_send); agents may always set it
# back or off.
#
# Each member is claimed before delivery: winback_email_sent_at is set by an
# UPDATE that re-checks the audience conditions (opt-out, confirmed address,
# the 90-day re-send rule), so it succeeds for one run only. A second run the
# same day, or one re-run late by OperationsCheck, finds nobody to send to.
# A delivery that raises restores the previous value, so that member is tried
# again on a later run, and the run moves on to the next member.
#
# A run sends at most PER_RUN_CAP emails (Gmail SMTP throttles around 100
# logins), oldest member id first; the rest go on later runs. Members skipped
# for the flag are not claimed and do not count toward the cap.
#
# One log line per run, counts only: no address, name or user id. A failed
# delivery is counted, never sent to Sentry (its message can name the address).
class WinbackEmailJob < ApplicationJob
  queue_as :default

  PER_RUN_CAP = 50
  BATCH_SIZE = 100
  FLAG = :winback_email

  # Stands in for "some admin": the flag is off for everyone exactly when it is
  # off for an admin.
  ANY_ADMIN = Struct.new(:admin?).new(true).freeze

  def perform
    @now = Time.current
    @counts = { sent: 0, failed: 0, skipped_flag: 0 }
    send_to_audience if FeatureFlag.enabled?(FLAG, ANY_ADMIN)
    Rails.logger.info({ event: 'winback_email.run', **@counts })
  end

  private

  def send_to_audience
    WinbackAudience.call(now: @now).find_each(batch_size: BATCH_SIZE, order: :asc) do |user|
      break if @counts[:sent] >= PER_RUN_CAP

      deliver_to(user)
    end
  end

  def deliver_to(user)
    return @counts[:skipped_flag] += 1 unless FeatureFlag.enabled?(FLAG, user)
    return unless claim(user)

    begin
      WinbackMailer.recap(user.id).deliver_now
      @counts[:sent] += 1
    rescue StandardError
      release(user)
      @counts[:failed] += 1
    end
  end

  # True only for the run whose UPDATE wins: the audience conditions are
  # checked again inside the same statement.
  def claim(user)
    WinbackAudience.call(now: @now).where(id: user.id)
                   .update_all(winback_email_sent_at: @now)
                   .positive?
  end

  def release(user)
    User.where(id: user.id, winback_email_sent_at: @now)
        .update_all(winback_email_sent_at: user.winback_email_sent_at)
  end
end
