# frozen_string_literal: true

# Aggregates the numbers behind the admin dashboard so controllers and views
# stay thin. Scalars are returned bare; time series are returned in the shape
# Chartkick wants ({ Date => count } for single series, or an array of
# { name:, data: } hashes for multi-series charts).
#
# Trend windows default to 30 days. Note that AI-usage history is bounded by
# ThrottleLog retention (ThrottleLog::RETENTION, 31 days), so prompt trends
# only have as much history as the prune window keeps.
class AdminMetrics # rubocop:disable Metrics/ClassLength -- every admin aggregation lives here on purpose; the split is idea I-045
  DEFAULT_DAYS = 30
  WINBACK_WEEKS = 12
  # Season review and My baits: one window, so the two can be compared.
  LOGBOOK_PAGE_WINDOW = 28.days
  LAPSED_BUCKETS = ['Active (<30 days)', 'Quiet 30–59 days', 'Quiet 60–89 days', 'Quiet 90+ days'].freeze

  # Per week (idx, starts_at, ends_at, quiet_since): anglers with an event in
  # the week whose latest earlier event is before quiet_since (week start
  # minus 30 days). A first-ever event has no earlier one, so it is no return.
  RETURNED_SQL = <<~SQL.squish
    WITH events AS (%<events>s),
    weeks (idx, starts_at, ends_at, quiet_since) AS (VALUES %<weeks>s)
    SELECT weeks.idx, COUNT(DISTINCT events.user_id)
    FROM weeks
    JOIN events ON events.created_at >= weeks.starts_at AND events.created_at < weeks.ends_at
    WHERE EXISTS (
      SELECT 1 FROM events earlier
      WHERE earlier.user_id = events.user_id AND earlier.created_at < weeks.quiet_since
    ) AND NOT EXISTS (
      SELECT 1 FROM events recent
      WHERE recent.user_id = events.user_id
        AND recent.created_at >= weeks.quiet_since AND recent.created_at < weeks.starts_at
    )
    GROUP BY weeks.idx
  SQL

  # Win-back email (S2F-013): a recipient "came back" with a catch logged or a
  # spot saved after their send (created_at, as in AnglerActivity).
  WINBACK_EMAIL_WINDOW = 30.days
  WINBACK_CAME_BACK_SQL = <<~SQL.squish
    EXISTS (SELECT 1 FROM catches WHERE catches.user_id = users.id
              AND catches.created_at > users.winback_email_sent_at)
    OR EXISTS (SELECT 1 FROM user_spots WHERE user_spots.user_id = users.id
              AND user_spots.created_at > users.winback_email_sent_at)
  SQL

  # Shown anglers (users rows) with a catch or saved spot in the 7 days after
  # they saw the welcome-back card; the moment of seeing it does not count.
  WELCOME_BACK_CONVERTED_SQL = <<~SQL.squish
    COUNT(DISTINCT users.id) FILTER (WHERE EXISTS (
      SELECT 1 FROM (%<events>s) events
      WHERE events.user_id = users.id
        AND events.created_at > users.welcome_back_seen_at
        AND events.created_at <= users.welcome_back_seen_at + interval '7 days'
    ))
  SQL

  # Bite mode (S2F-040): the four counts bite_mode_stats reads, in order.
  BITE_MODE_SQL = "catches.logged_via = 'bite_mode'"
  BITE_MODE_COUNTS_SQL = [
    'COUNT(*)', "COUNT(*) FILTER (WHERE #{BITE_MODE_SQL})",
    'COUNT(DISTINCT catches.user_id)', "COUNT(DISTINCT catches.user_id) FILTER (WHERE #{BITE_MODE_SQL})"
  ].freeze

  # Catches sent late (S2F-204): the three counts late_catch_stats reads, in
  # order: all catches, those the server marked sent_late, anglers who sent one.
  LATE_CATCH_COUNTS_SQL = [
    'COUNT(*)', 'COUNT(*) FILTER (WHERE catches.sent_late)',
    'COUNT(DISTINCT catches.user_id) FILTER (WHERE catches.sent_late)'
  ].freeze

  # Catch times (S2F-230, S2F-231): the counts catch_time_stats reads, in order:
  # for each group its catches and those with a time zone. A catch is in one
  # group only: one sent late counts as late, however it was logged.
  CATCH_TIME_GROUPS_SQL = {
    form: "NOT catches.sent_late AND catches.logged_via IS DISTINCT FROM 'bite_mode'",
    bite: "NOT catches.sent_late AND catches.logged_via = 'bite_mode'",
    late: 'catches.sent_late'
  }.freeze
  CATCH_TIME_COUNTS_SQL = CATCH_TIME_GROUPS_SQL.values.flat_map do |group|
    ["COUNT(*) FILTER (WHERE #{group})", "COUNT(catches.caught_at_zone) FILTER (WHERE #{group})"]
  end.freeze

  # Smart catch form (S2F-101): the five counts smart_catch_form_stats reads,
  # in order: all catches, form catches (all but bite mode), prefilled form
  # catches, those saved with the prefill unchanged, anglers who logged.
  SMART_CATCH_FORM_COUNTS_SQL = [
    'COUNT(*)', "COUNT(*) FILTER (WHERE catches.logged_via IS DISTINCT FROM 'bite_mode')",
    "COUNT(*) FILTER (WHERE catches.logged_via IN ('smart_form_kept', 'smart_form_changed'))",
    "COUNT(*) FILTER (WHERE catches.logged_via = 'smart_form_kept')", 'COUNT(DISTINCT catches.user_id)'
  ].freeze

  # Personal bests (S2F-153): a form catch is any but bite mode (which has no
  # size fields); a sized one has a length or a weight. The four counts
  # personal_bests_stats reads, in order: all catches, form catches, form
  # catches with a size, anglers who logged.
  PERSONAL_BESTS_FORM_SQL = "catches.logged_via IS DISTINCT FROM 'bite_mode'"
  PERSONAL_BESTS_SIZED_SQL =
    "#{PERSONAL_BESTS_FORM_SQL} AND (catches.length IS NOT NULL OR catches.weight IS NOT NULL)".freeze
  PERSONAL_BESTS_COUNTS_SQL = [
    'COUNT(*)', "COUNT(*) FILTER (WHERE #{PERSONAL_BESTS_FORM_SQL})",
    "COUNT(*) FILTER (WHERE #{PERSONAL_BESTS_SIZED_SQL})", 'COUNT(DISTINCT catches.user_id)'
  ].freeze

  # Want to try (S2F-085): the four counts want_to_try_stats reads, in order;
  # :since is bound by Arel.sql.
  WANT_TO_TRY_COUNTS_SQL = [
    'COUNT(DISTINCT spots.id) FILTER (WHERE spots.want_to_try)',
    'COUNT(DISTINCT user_spots.user_id) FILTER (WHERE spots.want_to_try)',
    'COUNT(DISTINCT spots.id) FILTER (WHERE spots.created_at >= :since)',
    'COUNT(DISTINCT spots.id) FILTER (WHERE spots.want_to_try AND spots.created_at >= :since)'
  ].freeze

  # Light and moon (S2F-221): the solar date at a spot of a UTC timestamp.
  # Nothing validates spots.long, and a wild one would overflow the interval;
  # only a CASE is sure to test it before the sum. NULL then: no date matches.
  LIGHT_TIMES_SOLAR_DATE_SQL = <<~SQL.squish
    CASE WHEN spots.long BETWEEN -180 AND 180
         THEN (%<at>s + spots.long::float8 * interval '4 minutes')::date END
  SQL

  # The two counts light_times_stats reads, in order: anglers shown the card,
  # and those with a catch logged at that spot on the solar day after.
  LIGHT_TIMES_COUNTS_SQL = [
    'COUNT(DISTINCT user_spots.user_id)',
    <<~SQL.squish
      COUNT(DISTINCT user_spots.user_id) FILTER (WHERE EXISTS (
        SELECT 1 FROM catches
        WHERE catches.user_id = user_spots.user_id AND catches.spot_id = user_spots.spot_id
          AND #{format(LIGHT_TIMES_SOLAR_DATE_SQL, at: 'catches.created_at')}
            = #{format(LIGHT_TIMES_SOLAR_DATE_SQL, at: 'user_spots.light_times_seen_at')} + 1
      ))
    SQL
  ].freeze

  # Bite reports (S2F-092): the four counts bite_report_stats reads, in order.
  BITE_REPORT_COUNTS_SQL = [
    'COUNT(*)', 'COUNT(DISTINCT spot_reports.user_id)',
    'COUNT(*) FILTER (WHERE spot_reports.ice_thickness_in IS NOT NULL)'
  ].freeze

  # Shared catch signups (S2F-164): the three counts catch_share_signup_stats
  # reads, in order; :since and :source are bound by Arel.sql.
  CATCH_SHARE_SIGNUP_COUNTS_SQL = [
    'COUNT(*) FILTER (WHERE users.signup_source = :source AND users.created_at >= :since)',
    'COUNT(*) FILTER (WHERE users.created_at >= :since)',
    'COUNT(*) FILTER (WHERE users.signup_source = :source)'
  ].freeze

  def initialize(days: DEFAULT_DAYS)
    @days = days
    @since = days.days.ago
  end

  # ---------------------------------------------------------------- KPIs ----

  def kpis
    {
      total_users: anglers.count,
      total_spots: Spot.count,
      total_posts: Post.count,
      skipper_prompts: skipper_prompt_count,
      prompts_today: prompts_today,
      pending_reports: pending_reports_count
    }.merge(growth_counts)
  end

  def growth_counts
    {
      new_users_today: anglers.where(created_at: day_range).count,
      new_users_week: anglers.where(created_at: week_range).count,
      new_spots_today: Spot.where(created_at: day_range).count,
      new_spots_week: Spot.where(created_at: week_range).count
    }
  end

  # ------------------------------------------------------------ AI usage ----

  def prompts_per_day
    ThrottleLog.group_by_day(:timestamp, last: @days).count
  end

  # Stacked series: signed-in vs. guest (null user_id) prompts per day.
  def prompts_by_audience
    [
      { name: 'Signed-in', data: ThrottleLog.where.not(user_id: nil).group_by_day(:timestamp, last: @days).count },
      { name: 'Guest', data: ThrottleLog.where(user_id: nil).group_by_day(:timestamp, last: @days).count }
    ]
  end

  # Prompts in the rolling 24h window the global cap is measured against.
  def prompts_today
    ThrottleLog.where(timestamp: 1.day.ago..).count
  end

  def global_cap_limit
    AiController::GLOBAL_DAILY_PROMPT_LIMIT
  end

  def global_cap_pct
    return 0.0 if global_cap_limit.zero?

    ((prompts_today.to_f / global_cap_limit) * 100).round(1)
  end

  # [[User, prompt_count], ...] for the busiest signed-in users in the window.
  def top_ai_users(limit: 10)
    counts = ThrottleLog.where.not(user_id: nil)
                        .where(timestamp: @since..)
                        .group(:user_id)
                        .order(Arel.sql('COUNT(*) DESC'))
                        .limit(limit)
                        .count
    users = User.where(id: counts.keys).index_by(&:id)
    counts.filter_map { |user_id, count| [users[user_id], count] if users[user_id] }
  end

  def messages_by_role
    Message.group(:role).count
  end

  # The daily Skipper reports (SkipperDailyReport) in the window, oldest first:
  # prompts against each cap and failed answers, one row per UTC day.
  def skipper_daily_reports
    @skipper_daily_reports ||= SkipperDailyReport.recent(@days).to_a
  end

  # How close each day's busiest rolling 24 hours came to the global cap, with
  # the cap and the alert line to read it against.
  def skipper_cap_series
    reports = skipper_daily_reports
    [
      { name: 'Peak prompts in 24h', data: reports.to_h { |report| [report.day, report.peak_global_prompts] } },
      { name: 'Alert (80%)', data: reports.to_h { |report| [report.day, SkipperDailyReport.alert_threshold] } },
      { name: 'Global cap', data: reports.to_h { |report| [report.day, global_cap_limit] } }
    ]
  end

  def skipper_answer_errors_per_day
    skipper_daily_reports.to_h { |report| [report.day, report.answer_errors] }
  end

  # The caps the report is measured against (read-only: set in AiController).
  def skipper_caps
    { global: global_cap_limit, member: AiController::USER_PROMPT_LIMIT, guest: AiController::GUEST_PROMPT_LIMIT,
      alert_at: SkipperDailyReport.alert_threshold }
  end

  # ---------------------------------------------------------- Operations ----

  # The background queue right now (QueueHealth), or nil where Solid Queue is
  # not what runs the jobs. Counts, ages in seconds and task names only.
  def queue_health
    return unless QueueHealth.active?

    snapshot = QueueHealth.snapshot
    {
      healthy: snapshot.healthy?, problems: snapshot.problems, waiting_jobs: snapshot.waiting_count,
      oldest_waiting_age: snapshot.oldest_waiting_age, oldest_running_age: snapshot.oldest_running_age,
      failed_jobs: snapshot.failed_count, heartbeat_age: snapshot.heartbeat_age,
      missed_recurring: snapshot.missed_recurring
    }
  end

  # Failed jobs still in the failed table, by job class (FailedJobSweep drops
  # them after a day).
  def failed_jobs_by_class
    SolidQueue::FailedExecution.joins(:job).group('solid_queue_jobs.class_name').count
  end

  # Photo moderation's backlog: photos with no verdict that the sweep will
  # re-queue, and photos it has given up on (PhotoModerationSweep).
  def photo_moderation_backlog
    {
      waiting: PhotoModerationSweep.pending.count, given_up: PhotoModerationSweep.abandoned.count,
      daily_limit: PhotoModerationSweep.daily_limit
    }
  end

  # ---------------------------------------------------------- Engagement ----

  # Point-in-time "active in the last N" counts from Devise's last_sign_in_at.
  # We don't store a login-event history, so this is a snapshot, not a curve.
  def active_users_snapshot
    {
      'Today' => active_users(within: 1.day),
      'This week' => active_users(within: 7.days),
      'This month' => active_users(within: 30.days)
    }
  end

  def engagement_series
    [
      { name: 'Likes', data: Like.group_by_day(:created_at, last: @days).count },
      { name: 'Posts', data: Post.group_by_day(:created_at, last: @days).count },
      { name: 'Comments', data: Comment.group_by_day(:created_at, last: @days).count },
      { name: 'Follows', data: Follow.group_by_day(:created_at, last: @days).count }
    ]
  end

  # ------------------------------------------------------------ Win-back ----
  # Counts only, of the anglers AnglerActivity calls active (logged a catch,
  # saved a spot or posted a bite report). Each method is a fixed number of aggregate queries. Weeks
  # start on the app's week start (Monday) in Time.zone, like week_range.

  # { week start Date => distinct active anglers }, current week included.
  def weekly_active_anglers(weeks: WINBACK_WEEKS)
    AnglerActivity.events.group_by_week(:created_at, last: weeks, week_start: Date.beginning_of_week)
                  .distinct.count(:user_id)
  end

  # Anglers by whole days since their last event; never-active anglers are in
  # no bucket. Every key is always present.
  def lapsed_anglers
    counts = UserSpot.unscoped.from(AnglerActivity.last_active_at_by_user, :last_active)
                     .group(Arel.sql(lapsed_bucket_sql)).count
    LAPSED_BUCKETS.each_with_index.to_h { |label, index| [label, counts.fetch(index, 0)] }
  end

  # { week start Date => anglers who came back that week after 30+ quiet days }.
  def returned_anglers(weeks: WINBACK_WEEKS)
    starts = winback_week_starts(weeks)
    counts = UserSpot.connection.select_rows(returned_sql(starts)).to_h { |idx, count| [idx.to_i, count.to_i] }
    starts.each_with_index.to_h { |start, index| [start.to_date, counts.fetch(index, 0)] }
  end

  def winback_series
    [{ name: 'Active', data: weekly_active_anglers }, { name: 'Came back', data: returned_anglers }]
  end

  # { sent:, came_back:, pct: } for members sent the win-back email in the
  # last WINBACK_EMAIL_WINDOW (fixed, not the page's days). Counts only, one
  # query whatever the number of recipients.
  def winback_stats
    sent, came_back = anglers.where(winback_email_sent_at: WINBACK_EMAIL_WINDOW.ago..)
                             .pick(Arel.sql('COUNT(*)'), Arel.sql("COUNT(*) FILTER (WHERE #{WINBACK_CAME_BACK_SQL})"))
    { sent: sent, came_back: came_back, pct: percentage_of(came_back, sent) }
  end

  # ------------------------------------------------ Welcome-back card ----
  # Of the win-back anglers (AnglerActivity.anglers) shown the feed's
  # welcome-back card in the last 30 days, how many were active again
  # (AnglerActivity: a catch, a saved spot or a bite report) within 7 days
  # after seeing it. Counts only, in one query.
  #
  # Known approximation: welcome_back_seen_at holds only the latest showing per
  # angler, so an angler welcomed twice in 30 days counts once, measured from
  # the later showing. Acceptable at this scale.
  def welcome_back_stats
    shown, converted = welcome_back_counts
    {
      'Shown (last 30 days)' => shown,
      'Logged within 7 days' => converted,
      'Conversion %' => percentage_of(converted, shown)
    }
  end

  # Trophy notices (S2F-032): members told another angler beat their trophy
  # record in the last 7 days, and how many of them were active after it
  # (AnglerActivity: a catch, a saved spot or a bite report). users.trophy_beaten_notified_at is written only when a
  # notice is delivered, so it is one row per recipient. It holds only the
  # latest notice, so a member notified twice in 7 days counts once, measured
  # from the later notice. Two aggregate queries, however many were notified.
  def trophy_notice_stats
    notified = AnglerActivity.anglers.where(trophy_beaten_notified_at: 7.days.ago..)
    total = notified.count
    came_back = notified.where(events_after_trophy_notice.arel.exists).count
    {
      'Notified (last 7 days)' => total,
      'Came back after notice' => came_back,
      'Came back %' => percentage_of(came_back, total)
    }
  end

  # Bite mode (S2F-040): catches logged in the last 7 days (created_at, as in
  # AnglerActivity) by real, non-official anglers (the trophy notices
  # exclusion): how many came from bite mode (logged_via), the share as a
  # whole percent, how many anglers used it, and all catches per angler who
  # logged one. Counts only, one aggregate query.
  def bite_mode_stats
    all, bite_catches, loggers, bite_anglers = bite_mode_counts
    none = all.zero? # no catches means no loggers either
    { bite_catches: bite_catches, all_catches: all, share_pct: none ? 0 : (bite_catches * 100.0 / all).round,
      bite_anglers: bite_anglers, catches_per_active_angler: none ? 0.0 : (all.to_f / loggers).round(1) }
  end

  # Catches sent late (S2F-204), last 7 days (created_at: when the catch
  # arrived), real non-official anglers (the bite mode exclusion): catches the
  # server marked sent_late, all catches, the late share as a whole percent (0
  # with no catches), and anglers who sent one. Never worked out from caught_at:
  # anglers log old catches by hand. Counts only, one aggregate query.
  def late_catch_stats
    all, late, late_anglers = personal_bests_catches.where(created_at: 7.days.ago..)
                                                    .pick(*LATE_CATCH_COUNTS_SQL.map { |sql| Arel.sql(sql) })
    { late: late, all_catches: all, late_pct: all.zero? ? 0 : (late * 100.0 / all).round, late_anglers: late_anglers }
  end

  # { week start Date => { late:, all_catches: } }, the weekly_active_anglers
  # weeks, a week without catches as zeros. Two grouped queries whatever the
  # number of catches.
  def late_catches_per_week(weeks: WINBACK_WEEKS)
    by_week = personal_bests_catches.group_by_week(:created_at, last: weeks, week_start: Date.beginning_of_week)
    late = by_week.where(sent_late: true).count
    by_week.count.to_h { |week, all| [week, { late: late[week], all_catches: all }] }
  end

  # Catch times (S2F-230), last 7 days by created_at, real non-official anglers:
  # catches from the form, how many have a time zone, and that share as a whole
  # percent (0 with none); then catches from bite mode and catches sent late,
  # and how many of each have one (S2F-231). Counts only, never which zones; one
  # aggregate query.
  def catch_time_stats
    form, form_zoned, bite, bite_zoned, late, late_zoned =
      personal_bests_catches.where(created_at: 7.days.ago..).pick(*CATCH_TIME_COUNTS_SQL.map { |sql| Arel.sql(sql) })
    { form:, form_zoned:, form_pct: form.zero? ? 0 : (form_zoned * 100.0 / form).round,
      bite:, bite_zoned:, late:, late_zoned: }
  end

  # What works here (S2F-062), last 7 days, real non-official anglers (the
  # bite mode exclusion): anglers shown the panel (users.spot_patterns_seen_at),
  # catches logged from its link (logged_via) and the anglers who logged them,
  # and the share of shown anglers who logged one as a whole percent. Counts
  # only, two aggregate queries.
  def spot_patterns_stats
    shown = AnglerActivity.anglers.where(spot_patterns_seen_at: 7.days.ago..).count
    link_catches, link_anglers = link_counts('spot_patterns', 7.days)
    { shown_anglers: shown, link_catches: link_catches, link_anglers: link_anglers,
      link_pct: shown.zero? ? 0 : (link_anglers * 100.0 / shown).round }
  end

  # Season review (S2F-241): anglers who opened a season page
  # (users.season_review_seen_at) and the catches logged from its button; see
  # logbook_page_stats.
  def season_review_stats = logbook_page_stats('season_review', :season_review_seen_at)

  # My baits (S2F-251): the same for Your baits (users.my_baits_seen_at).
  def my_baits_stats = logbook_page_stats('my_baits', :my_baits_seen_at)

  # Want to try (S2F-085), real non-official anglers (the bite mode
  # exclusion), soft-deleted spots left out: spots marked want to try now (a
  # spot leaves the mark at its first catch), anglers with at least one, spots
  # saved in the last 7 days (spots.created_at), how many of those are marked,
  # and that share as a whole percent. A co-owned spot counts once. Counts
  # only, one aggregate query.
  def want_to_try_stats
    marked, anglers, saved7, marked7 =
      UserSpot.unscoped.joins(:spot).where(user_id: AnglerActivity.anglers.select(:id), spots: { deleted_at: nil })
              .pick(*WANT_TO_TRY_COUNTS_SQL.map { |sql| Arel.sql(sql, since: 7.days.ago) })
    { marked_spots: marked, marked_anglers: anglers, saved_7d: saved7, marked_7d: marked7,
      marked_pct_7d: saved7.zero? ? 0 : (marked7 * 100.0 / saved7).round }
  end

  # Trip forecast (S2F-082), last 7 days, real non-official anglers (the bite
  # mode exclusion): anglers shown a trip's forecast frame
  # (users.trip_forecast_seen_at), how many of them were active in the same 7
  # days (logged a catch, saved a spot or posted a bite report,
  # AnglerActivity), and that share as a
  # whole percent. Counts only, two aggregate queries.
  def trip_forecast_stats
    shown_relation = AnglerActivity.anglers.where(trip_forecast_seen_at: 7.days.ago..)
    shown = shown_relation.count
    active = AnglerActivity.events.where(created_at: 7.days.ago.., user_id: shown_relation.select(:id))
                           .distinct.count(:user_id)
    { shown_anglers: shown, active_shown_anglers: active,
      active_pct: shown.zero? ? 0 : (active * 100.0 / shown).round }
  end

  # Light and moon (S2F-221), real non-official anglers (the bite mode
  # exclusion), soft-deleted spots left out: anglers shown the card on their
  # own spot page in the last 7 days (user_spots.light_times_seen_at, the
  # latest recorded showing per spot), how many of them logged a catch
  # (created_at) at that same spot the next day by the spot's solar date, and
  # that share as a whole percent. A rough guide: reopens within 48 hours are
  # not recorded, and an older fish typed in the next day counts. Counts only,
  # one aggregate query; the longitude is read inside the SQL, never selected.
  def light_times_stats
    shown, next_day =
      UserSpot.unscoped.joins(:spot)
              .where(user_id: AnglerActivity.anglers.select(:id), spots: { deleted_at: nil },
                     light_times_seen_at: 7.days.ago..)
              .pick(*LIGHT_TIMES_COUNTS_SQL.map { |sql| Arel.sql(sql) })
    { shown_anglers: shown, next_day_anglers: next_day,
      next_day_pct: shown.zero? ? 0 : (next_day * 100.0 / shown).round }
  end

  # Smart catch form (S2F-101), last 7 days, real non-official anglers (the
  # bite mode exclusion): form catches (all but bite mode), those from a
  # prefilled form (logged_via smart_form_kept/smart_form_changed), those saved
  # with the prefill unchanged, the unchanged share of prefilled catches as a
  # whole percent, and all catches per angler who logged one. Counts only, one
  # aggregate query.
  def smart_catch_form_stats
    all, form_catches, prefilled, kept, loggers = smart_catch_form_counts
    { form_catches: form_catches, prefilled: prefilled, kept: kept,
      kept_pct: prefilled.zero? ? 0 : (kept * 100.0 / prefilled).round,
      catches_per_active_angler: all.zero? ? 0.0 : (all.to_f / loggers).round(1) }
  end

  # Personal bests (S2F-153), last 7 days, real non-official anglers (the
  # bite mode exclusion): form catches (all but bite mode), those saved with a
  # length or weight, that share as a whole percent (0 with no form catches),
  # and all catches per angler who logged one. Counts only, one aggregate query.
  def personal_bests_stats
    personal_bests_row(*personal_bests_catches.where(created_at: 7.days.ago..)
                                              .pick(*PERSONAL_BESTS_COUNTS_SQL.map { |sql| Arel.sql(sql) }))
  end

  # { week start Date => personal_bests_stats figures for that week }, the
  # weekly_active_anglers weeks, a week without catches as zeros. Four grouped
  # queries whatever the number of catches: the before/after view for the
  # personal_bests flag.
  def personal_bests_per_week(weeks: WINBACK_WEEKS)
    all, form, sized, loggers = personal_bests_weekly_counts(weeks)
    all.to_h { |week, count| [week, personal_bests_row(count, form[week], sized[week], loggers[week])] }
  end

  # Bite reports (S2F-092), last 7 days (created_at), real non-official
  # anglers (the bite mode exclusion): reports posted, anglers who posted one,
  # reports with an ice thickness, and reports currently under review (a
  # pending Report). Counts only, one aggregate query.
  def bite_report_stats
    reports, anglers, with_ice, under_review =
      bite_reports_by_anglers.where(created_at: 7.days.ago..)
                             .pick(*BITE_REPORT_COUNTS_SQL.map { |sql| Arel.sql(sql) }, under_review_count_sql)
    { reports: reports, anglers: anglers, with_ice: with_ice, under_review: under_review }
  end

  # { week start Date => bite reports posted }, the same weeks as
  # weekly_active_anglers and the same population as bite_report_stats.
  def bite_reports_per_week(weeks: WINBACK_WEEKS)
    bite_reports_by_anglers.group_by_week(:created_at, last: weeks, week_start: Date.beginning_of_week).count
  end

  # Shared catch signups (S2F-164), real non-official anglers (the bite mode
  # exclusion), unconfirmed accounts included: signups from a shared catch link
  # (users.signup_source, S2F-163) in the last 7 days, all signups in the last
  # 7 days, signups from a shared link in total, and how many of that total
  # were ever active (AnglerActivity: a catch, a saved spot or a bite report).
  # Counts only, two aggregate queries.
  def catch_share_signup_stats
    source = 'catch_share'
    week, all_week, total =
      AnglerActivity.anglers
                    .pick(*CATCH_SHARE_SIGNUP_COUNTS_SQL.map { |sql| Arel.sql(sql, since: 7.days.ago, source:) })
    active = AnglerActivity.anglers.where(signup_source: source, id: AnglerActivity.events.select(:user_id)).count
    { week:, all_week:, total:, active: }
  end

  # ------------------------------------------------ Activation & retention ----

  # Returns [[stage, user_count, pct_of_signups], ...] for the activation
  # funnel: signed up -> saved a spot -> used Skipper -> posted.
  def activation_funnel
    signed_up = anglers.count
    [
      ['Signed up', signed_up],
      ['Saved a spot', anglers.joins(:user_spots).distinct.count],
      ['Used Skipper', skipper_user_count],
      ['Posted', anglers.joins(:posts).distinct.count]
    ].map { |label, count| [label, count, percentage_of(count, signed_up)] }
  end

  def returning_user_pct
    percentage_of(anglers.where('sign_in_count > 1').count, anglers.count)
  end

  def sign_in_count_distribution
    {
      'Never' => anglers.where(sign_in_count: 0).count,
      'Once' => anglers.where(sign_in_count: 1).count,
      '2–4' => anglers.where(sign_in_count: 2..4).count,
      '5–9' => anglers.where(sign_in_count: 5..9).count,
      '10+' => anglers.where('sign_in_count >= 10').count
    }
  end

  # -------------------------------------------------- Growth & moderation ----

  def new_users_per_day
    anglers.group_by_day(:created_at, last: @days).count
  end

  def new_spots_per_day
    Spot.group_by_day(:created_at, last: @days).count
  end

  def reports_per_day
    Report.group_by_day(:created_at, last: @days).count
  end

  def pending_reports_count
    Report.pending.count
  end

  # [[User, flagged_item_count], ...] for users currently over the posting
  # suspension threshold. One aggregate query per content type — no per-user
  # User#posting_suspended? loop (which would be N+1).
  def suspended_users
    counts = pending_post_counts.merge(pending_spot_counts) { |_user_id, posts, spots| posts + spots }
    flagged = counts.select { |_user_id, n| n >= User::POSTING_SUSPENSION_THRESHOLD }
    users = User.where(id: flagged.keys).index_by(&:id)
    flagged.filter_map { |user_id, n| [users[user_id], n] if users[user_id] }
           .sort_by { |_user, n| -n }
  end

  # Blog views (BlogPageView): one row per page, /agentic-flow and the /blog index first,
  # then published posts in story order. Each has its all-time visitors (one a
  # day each, bots and admins never counted), those in the last 7 days, and
  # whether the count shows publicly (never the index's; the others from
  # BlogPageView::PUBLIC_THRESHOLD). Two grouped queries.
  def blog_view_stats
    totals = BlogPageView.totals
    recent = BlogPageView.where(viewed_on: 6.days.ago.to_date..).group(:page).count
    blog_view_pages.map do |page, label, public_page|
      total = totals.fetch(page, 0)
      shown = public_page && BlogPageView.public_count(total).present?
      { label:, total:, last_7d: recent.fetch(page, 0), shown: }
    end
  end

  # Every blog view so far, adding up day by day: { Date => all views up to and
  # including that day }, from the first counted day to today, with quiet days
  # flat. Ends on the sum of blog_view_stats totals: same pages, and the
  # BEFORE_COUNTING estimate is there from the start. Empty before the first
  # view. One grouped query.
  def blog_views_running_total
    by_day = BlogPageView.where(page: blog_view_pages.map(&:first)).group(:viewed_on).count
    return {} if by_day.empty?

    total = BlogPageView::BEFORE_COUNTING.values.sum
    (by_day.keys.min..Time.zone.today).index_with { |day| total += by_day.fetch(day, 0) }
  end

  # The A to F grades of every blog post, newest first (BlogGrade; no queries).
  def blog_grades = BlogGrade.for_all_posts

  # [page key, label, can show publicly] for each counted page.
  def blog_view_pages
    [[BlogPageView::AGENTIC_FLOW, 'Agentic workflow page (/agentic-flow)', true],
     [BlogPageView::INDEX, 'Blog index (/blog)', false]] +
      BlogPost.published.map { |post| [post.slug, post.title, true] }
  end

  private

  # Distinct flagged posts per author.
  def pending_post_counts
    Post.joins(:reports).where(reports: { status: :pending })
        .group(:user_id).distinct.count(:id)
  end

  # Distinct flagged spots per owner (spots are owned through user_spots).
  def pending_spot_counts
    Spot.joins(:reports, :user_spots).where(reports: { status: :pending })
        .group('user_spots.user_id').distinct.count('spots.id')
  end

  def skipper_user_count
    anglers.joins(chats: :messages).where(messages: { role: 'user' }).distinct.count
  end

  # Every count of people here is of real anglers: the automated smoke-test
  # accounts (the dedicated one and the sign-up accounts a run creates and
  # deletes) would otherwise show up as daily sign-ups and sign-ins.
  def anglers
    User.real
  end

  # [shown, converted]: an EXISTS over AnglerActivity.events per shown angler,
  # aggregated in the database (one query whatever the number of anglers).
  def welcome_back_counts
    converted = format(WELCOME_BACK_CONVERTED_SQL, events: AnglerActivity.events.to_sql)
    AnglerActivity.anglers.where(welcome_back_seen_at: 30.days.ago..)
                  .pick(Arel.sql('COUNT(DISTINCT users.id)'), Arel.sql(converted))
                  .map(&:to_i)
  end

  # [all catches, bite-mode catches, anglers who logged, anglers who used bite
  # mode] for bite_mode_stats, in one aggregate query.
  def bite_mode_counts
    Catch.unscoped.where(user_id: AnglerActivity.anglers.select(:id), created_at: 7.days.ago..)
         .pick(*BITE_MODE_COUNTS_SQL.map { |sql| Arel.sql(sql) })
  end

  # SMART_CATCH_FORM_COUNTS_SQL for smart_catch_form_stats, in one aggregate
  # query over the bite_mode_counts population and window.
  def smart_catch_form_counts
    Catch.unscoped.where(user_id: AnglerActivity.anglers.select(:id), created_at: 7.days.ago..)
         .pick(*SMART_CATCH_FORM_COUNTS_SQL.map { |sql| Arel.sql(sql) })
  end

  # Catches by AnglerActivity.anglers (the bite_mode_counts population), any
  # time; also read by the catches sent late figures.
  def personal_bests_catches
    Catch.unscoped.where(user_id: AnglerActivity.anglers.select(:id))
  end

  # [all, form, form with a size, loggers], each { week start Date => count }
  # over the weekly_active_anglers weeks: four grouped queries.
  def personal_bests_weekly_counts(weeks)
    by_week = personal_bests_catches.group_by_week(:created_at, last: weeks, week_start: Date.beginning_of_week)
    [by_week.count, by_week.where(PERSONAL_BESTS_FORM_SQL).count, by_week.where(PERSONAL_BESTS_SIZED_SQL).count,
     by_week.distinct.count(:user_id)]
  end

  # One personal bests row from [all catches, form, form with a size, loggers].
  def personal_bests_row(all, form, sized, loggers)
    { form_catches: form, with_size: sized, with_size_pct: form.zero? ? 0 : (sized * 100.0 / form).round,
      catches_per_active_angler: all.zero? ? 0.0 : (all.to_f / loggers).round(1) }
  end

  # A logbook page's numbers over the last LOGBOOK_PAGE_WINDOW (such a page is
  # looked at once or twice a season), real non-official anglers (the bite mode
  # exclusion): anglers who opened it (`seen_at`, the users column with the
  # latest opening), catches logged from its button (logged_via `via`, by
  # created_at) and the anglers who logged them, and those anglers as a whole
  # percent of the openers: 0 when nobody opened it, not capped at 100. Counts
  # only, two aggregate queries.
  def logbook_page_stats(via, seen_at)
    opened = AnglerActivity.anglers.where(seen_at => LOGBOOK_PAGE_WINDOW.ago..).count
    link_catches, link_anglers = link_counts(via, LOGBOOK_PAGE_WINDOW)
    { opened_anglers: opened, link_catches: link_catches, link_anglers: link_anglers,
      link_pct: opened.zero? ? 0 : (link_anglers * 100.0 / opened).round }
  end

  # [catches logged from the link marked `via` in the last `window`, distinct
  # anglers who did] for spot_patterns_stats and logbook_page_stats, in one
  # aggregate query.
  def link_counts(via, window)
    Catch.unscoped.where(user_id: AnglerActivity.anglers.select(:id), created_at: window.ago.., logged_via: via)
         .pick(Arel.sql('COUNT(*)'), Arel.sql('COUNT(DISTINCT catches.user_id)'))
  end

  # Bite reports by AnglerActivity.anglers, review state ignored (an admin
  # number, not a feed).
  def bite_reports_by_anglers
    SpotReport.unscoped.where(user_id: AnglerActivity.anglers.select(:id))
  end

  # COUNT of bite reports with a pending Report, for bite_report_stats.
  def under_review_count_sql
    pending = Report.unscoped.pending.where(reportable_type: SpotReport.name)
                    .where(Report.arel_table[:reportable_id].eq(SpotReport.arel_table[:id]))
    Arel.sql("COUNT(*) FILTER (WHERE EXISTS (#{pending.select(1).to_sql}))")
  end

  # 0 = active (<30 days), 1 = 30-59, 2 = 60-89, 3 = 90+ days since last event.
  def lapsed_bucket_sql
    now = Time.zone.now
    ActiveRecord::Base.sanitize_sql_array(
      ['CASE WHEN last_active_at > ? THEN 0 WHEN last_active_at > ? THEN 1 WHEN last_active_at > ? THEN 2 ELSE 3 END',
       now - 30.days, now - 60.days, now - 90.days]
    )
  end

  # The start of each of the last `weeks` weeks, oldest first, current included.
  def winback_week_starts(weeks)
    current = Time.zone.now.beginning_of_week
    (weeks - 1).downto(0).map { |back| current - back.weeks }
  end

  def returned_sql(starts)
    rows = starts.each_with_index.map do |start, index|
      ActiveRecord::Base.sanitize_sql_array(
        ['(?, ?::timestamp, ?::timestamp, ?::timestamp)', index, start, start + 1.week, start - 30.days]
      )
    end
    format(RETURNED_SQL, events: AnglerActivity.events.to_sql, weeks: rows.join(', '))
  end

  # A catch or saved spot of the outer `users` row made after its notice
  # (correlated, for an EXISTS in trophy_notice_stats).
  def events_after_trophy_notice
    AnglerActivity.events.where('user_spots.user_id = users.id')
                  .where('user_spots.created_at > users.trophy_beaten_notified_at')
  end

  def percentage_of(part, whole)
    whole.zero? ? 0.0 : ((part.to_f / whole) * 100).round(1)
  end

  def active_users(within:)
    anglers.where(last_sign_in_at: within.ago..).count
  end

  # Lifetime Skipper prompts. Messages persist, so this survives ThrottleLog
  # pruning; ThrottleLog is only used for the rolling-window cap figures.
  def skipper_prompt_count
    Message.where(role: 'user').count
  end

  def day_range
    Time.zone.now.all_day
  end

  def week_range
    Time.zone.now.all_week
  end
end
