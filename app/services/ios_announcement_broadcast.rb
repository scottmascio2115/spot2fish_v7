# frozen_string_literal: true

require 'net/smtp'

# Bulk-delivers the one-off iOS-app-announcement email over a SINGLE authenticated
# SMTP connection. ActionMailer opens a fresh connection (and re-authenticates)
# per message, which Gmail throttles at ~100 logins ("454 4.7.0 Too many login
# attempts") — so a connection-per-message blast dies almost immediately. One
# login + many `send_message` calls avoids that.
#
# Goes to two pools over the one connection: enrolled real members and enrolled
# email prospects (leads). A prospect whose email already belongs to a member is
# skipped so we never double-email someone who is both.
#
# Idempotent: each recipient's send is claimed atomically (NULL -> now on
# ios_announcement_sent_at) before delivery, so a re-run / second invocation only
# targets recipients not yet sent and never double-sends. A per-recipient failure
# releases that claim and the batch continues, so one bad address — or a daily-cap
# cutoff partway through — just leaves those recipients to be retried on a later run.
class IosAnnouncementBroadcast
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
    with_smtp do |smtp|
      pending_users.find_each { |user| deliver_one(smtp, user, name: user.name) }
      pending_prospects.find_each { |prospect| deliver_one(smtp, prospect) }
    end
    Result.new(sent: @sent, failed: @failed)
  end

  private

  def deliver_one(smtp, record, name: nil)
    return unless claim(record) # already sent (or being sent) — skip

    send_message(smtp, record.email, name)
    @sent += 1
  rescue StandardError => e
    # Deliberately not reported to Sentry: the error and this line name the
    # recipient's address. The broadcast is run by hand from a console, the
    # failure is counted in the summary it prints, and a re-run retries it.
    release(record) # delivery failed: let this recipient — and only this one — retry
    @failed += 1
    log("  ! #{record.email}: #{e.class}: #{e.message.to_s.lines.first&.strip}")
  end

  def send_message(smtp, email, name)
    mail = IosAnnouncementMailer.announce(email: email, name: name)
    smtp.send_message(mail.encoded, mail.from.first, mail.destinations)
  end

  def pending_users
    User.marketing_recipients.where(ios_announcement_sent_at: nil)
  end

  # Skip prospects whose email is already a member — they get (or got) the member
  # send above, so we don't want to email them twice. Addresses are compared
  # case-insensitively (prospects are typed in by hand; members are stored
  # lower-cased), and of several prospect rows for one address only the oldest
  # is mailed.
  def pending_prospects
    EmailProspect.enrolled.where(ios_announcement_sent_at: nil)
                 .where.not(email: [nil, ''])
                 .where('LOWER(email_prospects.email) NOT IN (SELECT LOWER(users.email) FROM users)')
                 .where(<<~SQL.squish)
                   NOT EXISTS (
                     SELECT 1 FROM email_prospects earlier
                     WHERE LOWER(earlier.email) = LOWER(email_prospects.email)
                       AND earlier.id < email_prospects.id
                   )
                 SQL
  end

  # Atomically flip NULL -> now; true only for the claim that wins, so duplicate
  # runs can't both deliver to the same recipient.
  def claim(record)
    record.class.where(id: record.id, ios_announcement_sent_at: nil)
          .update_all(ios_announcement_sent_at: Time.current)
          .positive?
  end

  def release(record)
    record.class.where(id: record.id).update_all(ios_announcement_sent_at: nil)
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
