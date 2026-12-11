# frozen_string_literal: true

# Aggregates the numbers behind the admin dashboard so controllers and views
# stay thin. Scalars are returned bare; time series are returned in the shape
# Chartkick wants ({ Date => count } for single series, or an array of
# { name:, data: } hashes for multi-series charts).
#
# Trend windows default to 30 days. Note that AI-usage history is bounded by
# ThrottleLog retention (ThrottleLog::RETENTION, 31 days), so prompt trends
# only have as much history as the prune window keeps.
class AdminMetrics # rubocop:disable Metrics/ClassLength
  DEFAULT_DAYS = 30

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
    Time.zone.now.beginning_of_day..Time.zone.now.end_of_day
  end

  def week_range
    Time.zone.now.beginning_of_week..Time.zone.now.end_of_week
  end
end
