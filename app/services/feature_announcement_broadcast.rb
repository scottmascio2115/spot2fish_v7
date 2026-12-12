# frozen_string_literal: true

require 'net/smtp'

# Bulk-delivers the one-off feature-announcement email over a SINGLE authenticated
# SMTP connection. ActionMailer opens a fresh connection (and re-authenticates)
# per message, which Gmail throttles at ~100 logins ("454 4.7.0 Too many login
# attempts") — so a connection-per-message blast dies almost immediately. One
# login + many `send_message` calls avoids that.
#
# Idempotent: each member's send is claimed atomically (NULL -> now on
# feature_announcement_sent_at) before delivery, so a re-run / second invocation
# only targets members not yet sent and never double-sends. A per-member failure
# releases that member's claim and the batch continues, so one bad address — or a
# daily-cap cutoff partway through — just leaves those members to be retried on a
# later run.
class FeatureAnnouncementBroadcast
  Result = Struct.new(:sent, :failed, keyword_init: true)

  def self.run(logger: nil)
    new(logger: logger).run
  end

  def initialize(logger: nil)
    @logger = logger
    @sent = 0
    @failed = 0
  end

  def run
    with_smtp { |smtp| pending.find_each { |user| deliver_one(smtp, user) } }
    Result.new(sent: @sent, failed: @failed)
  end

  private

  def deliver_one(smtp, user)
    return unless claim(user) # already sent (or being sent) — skip

    send_message(smtp, user)
    @sent += 1
  rescue StandardError => e
    # Deliberately not reported to Sentry: the error and this line name the
    # recipient's address. The broadcast is run by hand from a console, the
    # failure is counted in the summary it prints, and a re-run retries it.
    release(user) # delivery failed: let this member — and only this one — retry
    @failed += 1
    log("  ! #{user.email}: #{e.class}: #{e.message.to_s.lines.first&.strip}")
  end

  def send_message(smtp, user)
    mail = FeatureAnnouncementMailer.announce(user.id)
    smtp.send_message(mail.encoded, mail.from.first, mail.destinations)
  end

  def pending
    User.marketing_recipients.where(feature_announcement_sent_at: nil)
  end

  # Atomically flip NULL -> now; true only for the claim that wins, so duplicate
  # runs can't both deliver to the same member.
  def claim(user)
    User.where(id: user.id, feature_announcement_sent_at: nil)
        .update_all(feature_announcement_sent_at: Time.current)
        .positive?
  end

  def release(user)
    User.where(id: user.id).update_all(feature_announcement_sent_at: nil)
  end

  def with_smtp(&)
    s = ActionMailer::Base.smtp_settings
    smtp = Net::SMTP.new(s[:address], s[:port])
    smtp.enable_starttls_auto if s[:enable_starttls_auto]
    smtp.start(s[:domain], s[:user_name], s[:password], s[:authentication] || :plain, &)
  end

  def log(line)
    @logger&.call(line)
  end
end
