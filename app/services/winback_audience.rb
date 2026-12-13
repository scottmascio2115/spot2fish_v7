# frozen_string_literal: true

# Who the "Your spots are waiting" recap (WinbackMailer) is for: confirmed
# marketing recipients who did something once (a catch or a saved spot) and
# then went quiet for QUIET, and who were not sent the recap in the last
# RESEND_AFTER. Opting out of the winback type takes a member out.
#
# Activity is when a row was logged (`catches.created_at`,
# `user_spots.created_at`), never the back-datable `caught_at`, page views or
# sign-ins: the same definition as AnglerActivity. Unlike AnglerActivity, the
# founder stays in (User.marketing_recipients keeps him; it is his own logbook).
#
# Returns a relation filtered entirely in SQL (EXISTS / NOT EXISTS), so the
# caller (S2F-015's job) can batch, cap and claim over it.
class WinbackAudience
  QUIET = 30.days
  RESEND_AFTER = 90.days

  def self.call(now: Time.current)
    reachable.merge(lapsed(now)).where(not_sent_since(now - RESEND_AFTER))
  end

  # Confirmed marketing recipients who did not opt out of win-back emails.
  def self.reachable
    User.marketing_recipients.where.not(confirmed_at: nil).where.not('? = ANY(users.email_opt_outs)', 'winback')
  end

  # Logged a catch or saved a spot once, but neither since `now - QUIET`.
  def self.lapsed(now)
    User.where(activity(Catch).exists.or(activity(UserSpot).exists))
        .where.not(activity(Catch, since: now - QUIET).exists)
        .where.not(activity(UserSpot, since: now - QUIET).exists)
  end

  # SELECT 1 FROM <model's table> WHERE user_id = users.id [AND created_at > since]
  def self.activity(model, since: nil)
    table = model.arel_table
    rows = table.project(Arel.sql('1')).where(table[:user_id].eq(User.arel_table[:id]))
    since ? rows.where(table[:created_at].gt(since)) : rows
  end

  def self.not_sent_since(time)
    sent_at = User.arel_table[:winback_email_sent_at]
    sent_at.eq(nil).or(sent_at.lt(time))
  end
  private_class_method :reachable, :lapsed, :activity, :not_sent_since
end
