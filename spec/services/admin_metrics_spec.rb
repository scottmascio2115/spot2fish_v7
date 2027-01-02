# frozen_string_literal: true

require 'rails_helper'

RSpec.describe AdminMetrics do
  subject(:metrics) { described_class.new }

  describe '#activation_funnel' do
    it 'counts distinct users reaching each stage with conversion percentages' do
      # A user who saved a spot, used Skipper, and posted.
      power_user = create(:user)
      power_user.spots << create(:spot)
      chat = create(:chat, user: power_user)
      create(:message, chat: chat, role: 'user')
      create(:post, user: power_user)

      # A user who only signed up.
      create(:user)

      funnel = metrics.activation_funnel.to_h { |label, count, pct| [label, [count, pct]] }

      expect(funnel['Signed up'][0]).to eq(2)
      expect(funnel['Saved a spot'][0]).to eq(1)
      expect(funnel['Used Skipper'][0]).to eq(1)
      expect(funnel['Posted'][0]).to eq(1)
      expect(funnel['Saved a spot'][1]).to eq(50.0)
    end
  end

  describe '#suspended_users' do
    it 'returns users at or over the posting-suspension threshold via one query path' do
      threshold = User::POSTING_SUSPENSION_THRESHOLD
      offender = create(:user)

      threshold.times do
        post = create(:post, user: offender)
        create(:report, reportable: post)
      end

      # A user with a single flagged item stays under the threshold.
      clean = create(:user)
      create(:report, reportable: create(:post, user: clean))

      result = metrics.suspended_users

      expect(result.map(&:first)).to include(offender)
      expect(result.map(&:first)).not_to include(clean)
      expect(result.find { |user, _| user == offender }.last).to eq(threshold)
    end
  end

  describe '#new_users_per_day' do
    it 'returns a date-keyed series covering the window' do
      create(:user)
      series = metrics.new_users_per_day

      expect(series).to be_a(Hash)
      expect(series.values.sum).to be >= 1
      expect(series.keys).to all(be_a(Date))
    end
  end

  describe '#global_cap_pct' do
    it 'reports recent prompts as a percentage of the global daily cap' do
      create(:throttle_log, timestamp: 1.hour.ago)
      expected = (1.0 / AiController::GLOBAL_DAILY_PROMPT_LIMIT * 100).round(1)

      expect(metrics.global_cap_pct).to eq(expected)
    end
  end

  describe 'operations' do
    include QueueState

    it 'has no queue health where Solid Queue does not run the jobs' do
      solid_queue_active(active: false)

      expect(metrics.queue_health).to be_nil
    end

    it 'summarises a healthy queue' do
      solid_queue_active
      register_queue_processes(heartbeat: 20.seconds.ago)

      expect(metrics.queue_health).to include(healthy: true, problems: [], waiting_jobs: 0, failed_jobs: 0,
                                              missed_recurring: [])
      expect(metrics.queue_health[:heartbeat_age]).to be_between(19, 22)
    end

    it 'says what is wrong with an unhealthy one, and which job classes failed' do
      solid_queue_active
      register_queue_processes
      queue_job(:ready, at: 30.minutes.ago)
      2.times { queue_job(:failed, job_class: 'UserWelcomeJob') }

      health = metrics.queue_health

      expect(health).to include(healthy: false, waiting_jobs: 1, failed_jobs: 2)
      expect(health[:oldest_waiting_age]).to be_between(1799, 1802)
      expect(health[:problems]).to contain_exactly(a_string_matching(/oldest waiting job has waited \d+s/),
                                                   '2 failed job(s) are waiting in the failed table')
      expect(metrics.failed_jobs_by_class).to eq('UserWelcomeJob' => 2)
    end

    it 'counts the photos waiting for the moderation sweep and the ones it gave up on', :photo_moderation do
      waiting, given_up = Array.new(2) do
        create(:post).tap do |post|
          post.photo.attach(io: StringIO.new(SecureRandom.hex), filename: 'x.png', content_type: 'image/png')
          post.photo.blob.update_columns(created_at: 2.hours.ago)
        end
      end
      PhotoModerationSweep::MAX_ATTEMPTS.times { PhotoScreening.record_failure(given_up.photo.blob.id) }

      expect(waiting.photo).to be_attached
      expect(metrics.photo_moderation_backlog).to eq(waiting: 1, given_up: 1, daily_limit: 48)
    end
  end

  describe 'the Skipper daily report' do
    before do
      SkipperDailyReport.create!(day: 2.days.ago.to_date, prompts: 120, signed_in_prompts: 80, guest_prompts: 40,
                                 members_at_cap: 3, guests_at_cap: 5, answer_errors: 2, peak_global_prompts: 130,
                                 finalized_at: 1.day.ago)
      SkipperDailyReport.create!(day: 1.day.ago.to_date, prompts: 900, peak_global_prompts: 910, answer_errors: 7,
                                 cap_alerted_at: 1.day.ago, finalized_at: Time.current)
      SkipperDailyReport.create!(day: 45.days.ago.to_date, prompts: 5)
    end

    it 'lists the reports in the window, oldest first' do
      expect(metrics.skipper_daily_reports.map(&:prompts)).to eq([120, 900])
    end

    it 'charts each day\'s busiest 24 hours against the alert line and the cap' do
      series = metrics.skipper_cap_series

      expect(series.pluck(:name)).to eq(['Peak prompts in 24h', 'Alert (80%)', 'Global cap'])
      expect(series.first[:data]).to eq(2.days.ago.to_date => 130, 1.day.ago.to_date => 910)
      expect(series.second[:data].values.uniq).to eq([800])
      expect(series.third[:data].values.uniq).to eq([AiController::GLOBAL_DAILY_PROMPT_LIMIT])
    end

    it 'charts failed answers per day' do
      expect(metrics.skipper_answer_errors_per_day).to eq(2.days.ago.to_date => 2, 1.day.ago.to_date => 7)
    end

    it 'reports the caps as AiController sets them' do
      expect(metrics.skipper_caps).to eq(global: 1_000, member: 10, guest: 3, alert_at: 800)
    end
  end

  describe 'win-back metrics' do
    include ActiveSupport::Testing::TimeHelpers

    # Wednesday 9 December 2026, noon: this week started Monday 7 December.
    let(:now) { Time.zone.local(2026, 12, 9, 12) }
    let(:this_week) { Date.new(2026, 12, 7) }

    around { |example| travel_to(now) { example.run } }

    def log_catch(user, at:)
      create(:catch, :spotless, user: user, created_at: at)
    end

    def save_spot(user, at:)
      UserSpot.create!(user: user, spot: create(:spot), created_at: at)
    end

    describe '#weekly_active_anglers' do
      it 'counts each angler once per week across catches and saved spots' do
        both = create(:user)
        log_catch(both, at: now - 1.day)
        save_spot(both, at: now - 1.hour)
        spots_only = create(:user)
        save_spot(spots_only, at: now - 2.days)
        save_spot(spots_only, at: now - 2.days + 1.hour)
        old_week = create(:user)
        log_catch(old_week, at: now - 3.weeks)
        # Monday 00:00 belongs to the new week; Sunday 23:59 to the one before.
        save_spot(old_week, at: this_week.in_time_zone)
        log_catch(create(:user), at: this_week.in_time_zone - 1.minute)
        log_catch(create(:user), at: now - 13.weeks)

        series = metrics.weekly_active_anglers

        expect(series.keys).to eq((0..11).map { |n| this_week - (11 - n).weeks })
        expect(series[this_week]).to eq(3)
        expect(series[this_week - 1.week]).to eq(1)
        expect(series[this_week - 3.weeks]).to eq(1)
        expect(series[this_week - 2.weeks]).to eq(0)
        expect(series.values.sum).to eq(5)
        expect(metrics.weekly_active_anglers(weeks: 4).keys.first).to eq(this_week - 3.weeks)
      end
    end

    describe '#lapsed_anglers' do
      it 'buckets anglers by days since their last catch or saved spot' do
        { 10 => :catch, 45 => :spot, 75 => :catch, 120 => :spot }.each do |days, kind|
          angler = create(:user)
          log_catch(angler, at: now - 200.days) # an older event never decides the bucket
          kind == :catch ? log_catch(angler, at: now - days.days) : save_spot(angler, at: now - days.days)
        end
        create(:user) # never logged anything

        expect(metrics.lapsed_anglers).to eq(
          'Active (<30 days)' => 1, 'Quiet 30–59 days' => 1, 'Quiet 60–89 days' => 1, 'Quiet 90+ days' => 1
        )
      end

      it 'puts the 30, 60 and 90 day marks in the quieter bucket and returns every key when empty' do
        expect(metrics.lapsed_anglers.values).to eq([0, 0, 0, 0])

        [29, 30, 59, 60, 89, 90].each { |days| log_catch(create(:user), at: now - days.days) }

        expect(metrics.lapsed_anglers.values).to eq([1, 2, 2, 1])
      end
    end

    describe '#returned_anglers' do
      it 'counts anglers active again after 30+ quiet days' do
        returning = create(:user)
        log_catch(returning, at: this_week.in_time_zone - 31.days)
        save_spot(returning, at: now - 1.day)
        log_catch(create(:user), at: now - 1.hour) # first-ever activity is not a return
        regular = create(:user)
        log_catch(regular, at: now - 10.days)
        save_spot(regular, at: now - 1.hour)
        # Quiet exactly 30 days before the week started is not "more than 30".
        borderline = create(:user)
        log_catch(borderline, at: this_week.in_time_zone - 30.days)
        log_catch(borderline, at: now - 1.hour)
        # The same rule per week: back three weeks ago after two quiet months.
        earlier = create(:user)
        log_catch(earlier, at: now - 90.days)
        save_spot(earlier, at: now - 3.weeks)
        save_spot(earlier, at: now - 3.weeks + 1.hour)

        series = metrics.returned_anglers

        expect(series.keys).to eq(metrics.weekly_active_anglers.keys)
        expect(series[this_week]).to eq(1)
        expect(series[this_week - 3.weeks]).to eq(1)
        expect(series.values.sum).to eq(2)
        expect(metrics.returned_anglers(weeks: 2)).to eq(this_week - 1.week => 0, this_week => 1)
      end

      it 'judges a return by the latest earlier event, and counts an event at Monday 00:00 in its week' do
        # Active long ago, but also 10 days ago: not quiet for 30 days, so no return.
        steady = create(:user)
        log_catch(steady, at: now - 100.days)
        log_catch(steady, at: now - 10.days)
        save_spot(steady, at: now - 1.hour)
        # Back at the very first instant of this week after 40 quiet days.
        on_the_dot = create(:user)
        log_catch(on_the_dot, at: this_week.in_time_zone - 40.days)
        save_spot(on_the_dot, at: this_week.in_time_zone)

        expect(metrics.returned_anglers(weeks: 2)).to eq(this_week - 1.week => 0, this_week => 1)
      end
    end

    describe '#winback_series' do
      it 'pairs the weekly active and came-back series for Chartkick' do
        save_spot(create(:user), at: now - 1.hour)

        expect(metrics.winback_series).to eq([
                                               { name: 'Active', data: metrics.weekly_active_anglers },
                                               { name: 'Came back', data: metrics.returned_anglers }
                                             ])
      end
    end

    it 'win-back metrics leave out smoke-test and official accounts' do
      [create(:user, :smoke_test), create(:user, :official), create(:user, :founder)].each do |excluded|
        log_catch(excluded, at: now - 60.days)
        log_catch(excluded, at: now - 1.hour)
        save_spot(excluded, at: now - 1.hour)
      end

      expect(metrics.weekly_active_anglers.values).to all(eq(0))
      expect(metrics.lapsed_anglers.values).to all(eq(0))
      expect(metrics.returned_anglers.values).to all(eq(0))
    end

    # S2F-092: a bite report counts as activity. The spot is someone else's
    # public one, so the report brings no save with it.
    def post_bite_report(user, at:)
      create(:spot_report, user: user, spot: create(:spot, :public), created_at: at)
    end

    it 'weekly_active_anglers counts a bite-report-only angler' do
      reporter = create(:user)
      post_bite_report(reporter, at: now - 1.hour)
      post_bite_report(reporter, at: now - 3.weeks)
      log_catch(create(:user), at: now - 1.day)
      post_bite_report(create(:user, :smoke_test), at: now - 1.hour)

      series = metrics.weekly_active_anglers

      expect(series[this_week]).to eq(2)
      expect(series[this_week - 3.weeks]).to eq(1)
      expect(series.values.sum).to eq(3)
    end

    it 'lapsed_anglers puts a recent bite reporter in the active bucket' do
      reporter = create(:user)
      log_catch(reporter, at: now - 100.days)
      post_bite_report(reporter, at: now - 5.days)
      post_bite_report(create(:user), at: now - 45.days)

      expect(metrics.lapsed_anglers).to eq(
        'Active (<30 days)' => 1, 'Quiet 30–59 days' => 1, 'Quiet 60–89 days' => 0, 'Quiet 90+ days' => 0
      )
    end

    describe '#winback_stats' do
      def sent(at, **attrs)
        create(:user, winback_email_sent_at: at, **attrs)
      end

      it 'winback_stats counts sends and returns in the window' do
        by_catch = sent(now - 10.days)
        log_catch(by_catch, at: now - 5.days)
        by_spot = sent(now - 30.days) # the window's first instant is in
        save_spot(by_spot, at: now - 1.hour)
        before_only = sent(now - 10.days)
        log_catch(before_only, at: now - 20.days)
        save_spot(before_only, at: now - 15.days)
        same_instant = sent(now - 4.days) # activity exactly at the send is not "after"
        log_catch(same_instant, at: now - 4.days)
        sent(now - 1.day) # nothing since
        too_old = sent(now - 30.days - 1.second)
        log_catch(too_old, at: now - 2.days)
        never = create(:user, winback_email_sent_at: nil)
        log_catch(never, at: now - 2.days)
        smoke = sent(now - 2.days, smoke_test: true)
        log_catch(smoke, at: now - 1.day)

        expect(metrics.winback_stats).to eq(sent: 5, came_back: 2, pct: 40.0)
      end

      it 'winback_stats counts a spot saved after the send, not one saved at the same instant' do
        at_send = sent(now - 6.days)
        save_spot(at_send, at: now - 6.days)
        just_after = sent(now - 6.days)
        save_spot(just_after, at: now - 6.days + 1.second)

        expect(metrics.winback_stats).to eq(sent: 2, came_back: 1, pct: 50.0)
      end

      it 'winback_stats is zero, and 0% came back, when nothing was sent' do
        log_catch(create(:user), at: now - 1.day)

        expect(metrics.winback_stats).to eq(sent: 0, came_back: 0, pct: 0.0)
      end

      it 'winback_stats uses the fixed 30-day window, not the page window' do
        log_catch(sent(now - 20.days), at: now - 1.day)

        expect(described_class.new(days: 7).winback_stats).to eq(sent: 1, came_back: 1, pct: 100.0)
      end

      it 'winback_stats runs a constant number of queries' do
        add_recipients = lambda do |count|
          count.times do |i|
            angler = sent(now - (i % 25).days - 1.hour)
            log_catch(angler, at: now - (i % 25).days) if i.even?
            save_spot(angler, at: now - 1.minute) if (i % 3).zero?
          end
        end
        query_count = lambda do
          queries = 0
          counter = lambda do |*, payload|
            queries += 1 unless %w[SCHEMA TRANSACTION].include?(payload[:name])
          end
          ActiveSupport::Notifications.subscribed(counter, 'sql.active_record') { metrics.winback_stats }
          queries
        end

        add_recipients.call(3)
        with_three = query_count.call
        add_recipients.call(27)

        expect(query_count.call).to eq(with_three)
        expect(with_three).to eq(1)
        expect(metrics.winback_stats[:sent]).to eq(30)
      end
    end

    it 'win-back metrics run a constant number of queries' do
      query_count = lambda do
        queries = 0
        counter = lambda do |*, payload|
          queries += 1 unless %w[SCHEMA TRANSACTION].include?(payload[:name])
        end
        ActiveSupport::Notifications.subscribed(counter, 'sql.active_record') do
          metrics.weekly_active_anglers
          metrics.lapsed_anglers
          metrics.returned_anglers
          metrics.winback_series
        end
        queries
      end
      add_anglers = lambda do |count|
        count.times do |i|
          angler = create(:user)
          log_catch(angler, at: now - (i * 5).days)
          save_spot(angler, at: now - (i * 3).days)
        end
      end

      add_anglers.call(3)
      with_three = query_count.call
      add_anglers.call(27)

      expect(query_count.call).to eq(with_three)
      expect(with_three).to eq(5)
    end

    describe '#welcome_back_stats' do
      def shown(days_ago, *traits)
        create(:user, *traits, welcome_back_seen_at: now - days_ago.days)
      end

      it '#welcome_back_stats counts anglers shown the card in the last 30 days' do
        shown(3)
        shown(10)
        shown(40)
        create(:user) # never shown
        # Exactly 30 days ago is still inside the window; a minute more is not.
        create(:user, welcome_back_seen_at: now - 30.days - 1.minute)

        expect(metrics.welcome_back_stats['Shown (last 30 days)']).to eq(2)

        shown(30)
        expect(metrics.welcome_back_stats['Shown (last 30 days)']).to eq(3)
      end

      it '#welcome_back_stats counts a catch or saved spot within 7 days of seeing the card' do
        expect(metrics.welcome_back_stats).to eq(
          'Shown (last 30 days)' => 0, 'Logged within 7 days' => 0, 'Conversion %' => 0.0
        )

        caught = shown(20)
        log_catch(caught, at: caught.welcome_back_seen_at + 2.days)
        saved = shown(25)
        save_spot(saved, at: saved.welcome_back_seen_at + 6.days)
        on_the_mark = shown(15) # the last instant of the 7 days still counts
        log_catch(on_the_mark, at: on_the_mark.welcome_back_seen_at + 7.days)
        too_late = shown(12)
        log_catch(too_late, at: too_late.welcome_back_seen_at + 9.days)
        just_late = shown(11)
        save_spot(just_late, at: just_late.welcome_back_seen_at + 7.days + 1.second)
        before = shown(5)
        log_catch(before, at: before.welcome_back_seen_at - 1.day)
        save_spot(before, at: before.welcome_back_seen_at - 40.days)
        at_the_moment = shown(4) # not after seeing it
        save_spot(at_the_moment, at: at_the_moment.welcome_back_seen_at)
        # Shown too long ago to be in the window, though they logged in time.
        old = shown(40)
        log_catch(old, at: old.welcome_back_seen_at + 1.day)

        expect(metrics.welcome_back_stats).to eq(
          'Shown (last 30 days)' => 7, 'Logged within 7 days' => 3, 'Conversion %' => 42.9
        )
        expect(metrics.welcome_back_stats.keys).to eq(['Shown (last 30 days)', 'Logged within 7 days', 'Conversion %'])
      end

      it '#welcome_back_stats leaves out smoke-test and official accounts' do
        [shown(3, :smoke_test), shown(3, :official), shown(3, :founder)].each do |excluded|
          log_catch(excluded, at: excluded.welcome_back_seen_at + 1.day)
          save_spot(excluded, at: excluded.welcome_back_seen_at + 1.day)
        end
        counted = shown(3)
        log_catch(counted, at: counted.welcome_back_seen_at + 1.day)

        expect(metrics.welcome_back_stats).to eq(
          'Shown (last 30 days)' => 1, 'Logged within 7 days' => 1, 'Conversion %' => 100.0
        )
      end

      it '#welcome_back_stats runs a constant number of queries' do
        query_count = lambda do
          queries = 0
          counter = lambda do |*, payload|
            queries += 1 unless %w[SCHEMA TRANSACTION].include?(payload[:name])
          end
          ActiveSupport::Notifications.subscribed(counter, 'sql.active_record') { metrics.welcome_back_stats }
          queries
        end
        add_shown = lambda do |count|
          count.times do |i|
            angler = shown(1 + i)
            log_catch(angler, at: angler.welcome_back_seen_at + 1.day)
            save_spot(angler, at: angler.welcome_back_seen_at + 2.days)
          end
        end

        add_shown.call(2)
        with_two = query_count.call
        add_shown.call(20)

        expect(query_count.call).to eq(with_two)
        expect(with_two).to be <= 2
      end
    end
  end

  describe '#trophy_notice_stats' do
    include ActiveSupport::Testing::TimeHelpers

    let(:now) { Time.zone.local(2026, 12, 9, 12) }

    around { |example| travel_to(now) { example.run } }

    def notified(at, **attrs)
      create(:user, trophy_beaten_notified_at: at, **attrs)
    end

    def log_catch(user, at:)
      create(:catch, :spotless, user: user, created_at: at)
    end

    def save_spot(user, at:)
      UserSpot.create!(user: user, spot: create(:spot), created_at: at)
    end

    it '#trophy_notice_stats counts members notified in the last 7 days' do
      notified(now - 1.day)
      notified(now - 6.days)
      notified(now - 9.days)
      create(:user)

      expect(metrics.trophy_notice_stats['Notified (last 7 days)']).to eq(2)
    end

    it '#trophy_notice_stats counts a catch or saved spot after the notice' do
      expect(metrics.trophy_notice_stats).to eq(
        'Notified (last 7 days)' => 0, 'Came back after notice' => 0, 'Came back %' => 0.0
      )

      catcher = notified(now - 3.days)
      log_catch(catcher, at: now - 2.days)
      saver = notified(now - 5.days)
      save_spot(saver, at: now - 1.day)
      before_only = notified(now - 2.days)
      log_catch(before_only, at: now - 4.days)
      save_spot(before_only, at: now - 2.days - 1.minute)
      # Active after an older notice that fell out of the window: not counted.
      stale = notified(now - 9.days)
      log_catch(stale, at: now - 1.day)

      expect(metrics.trophy_notice_stats).to eq(
        'Notified (last 7 days)' => 3, 'Came back after notice' => 2, 'Came back %' => 66.7
      )
    end

    it '#trophy_notice_stats includes a notice exactly 7 days old and not one a second older' do
      notified(now - 7.days)
      notified(now - 7.days - 1.second)
      notified(now - 8.days)

      expect(metrics.trophy_notice_stats['Notified (last 7 days)']).to eq(1)
    end

    it '#trophy_notice_stats does not count activity at the same instant as the notice' do
      at_notice = notified(now - 2.days)
      log_catch(at_notice, at: now - 2.days)
      save_spot(at_notice, at: now - 2.days)
      just_after = notified(now - 3.days)
      log_catch(just_after, at: now - 3.days + 1.second)

      expect(metrics.trophy_notice_stats).to eq(
        'Notified (last 7 days)' => 2, 'Came back after notice' => 1, 'Came back %' => 50.0
      )
    end

    it '#trophy_notice_stats leaves out smoke-test and official accounts' do
      [notified(now - 1.day), notified(now - 2.days)].each { |angler| log_catch(angler, at: now - 1.hour) }
      [create(:user, :smoke_test), create(:user, :official), create(:user, :founder)].each do |excluded|
        excluded.update_columns(trophy_beaten_notified_at: now - 1.day)
        log_catch(excluded, at: now - 1.hour)
        save_spot(excluded, at: now - 1.hour)
      end

      expect(metrics.trophy_notice_stats).to eq(
        'Notified (last 7 days)' => 2, 'Came back after notice' => 2, 'Came back %' => 100.0
      )
    end

    it '#trophy_notice_stats runs a constant number of queries' do
      query_count = lambda do
        queries = 0
        counter = lambda do |*, payload|
          queries += 1 unless %w[SCHEMA TRANSACTION].include?(payload[:name])
        end
        ActiveSupport::Notifications.subscribed(counter, 'sql.active_record') { metrics.trophy_notice_stats }
        queries
      end
      add_notified = lambda do |count|
        count.times do |i|
          angler = notified(now - (i % 6).days - 1.hour)
          log_catch(angler, at: now - (i % 3).days)
          save_spot(angler, at: now - (i % 4).days)
        end
      end

      add_notified.call(2)
      with_two = query_count.call
      add_notified.call(20)

      expect(query_count.call).to eq(with_two)
      expect(with_two).to be <= 2
    end
  end

  # Bite mode (S2F-040): catches logged from bite mode over the last 7 days.
  describe '#bite_mode_stats' do
    include ActiveSupport::Testing::TimeHelpers

    let(:now) { Time.zone.local(2026, 12, 9, 12) }

    around { |example| travel_to(now) { example.run } }

    def log_catch(user, at:, via: nil)
      create(:catch, :spotless, user: user, created_at: at, logged_via: via)
    end

    it 'bite_mode_stats counts bite-mode catches, share and anglers over 7 days, excluding test and house accounts' do
      biter, other_biter, form_only = create_list(:user, 3)
      log_catch(biter, at: now - 1.hour, via: 'bite_mode')
      log_catch(biter, at: now - 2.days, via: 'bite_mode')
      log_catch(biter, at: now - 3.days)
      log_catch(other_biter, at: now - 7.days, via: 'bite_mode')
      log_catch(form_only, at: now - 6.days)
      log_catch(form_only, at: now - 5.days)
      # Older than 7 days (a second past the edge): not counted.
      log_catch(form_only, at: now - 7.days - 1.second, via: 'bite_mode')
      log_catch(create(:user), at: now - 8.days)
      [create(:user, :smoke_test), create(:user, :official), create(:user, :founder)].each do |excluded|
        log_catch(excluded, at: now - 1.hour, via: 'bite_mode')
        log_catch(excluded, at: now - 1.hour)
      end

      expect(metrics.bite_mode_stats).to eq(
        bite_catches: 3, all_catches: 6, share_pct: 50, bite_anglers: 2, catches_per_active_angler: 2.0
      )
    end

    it 'bite_mode_stats rounds the share to a whole percent and the rate to one decimal' do
      biter, form_only, third = create_list(:user, 3)
      log_catch(biter, at: now - 1.day, via: 'bite_mode')
      log_catch(form_only, at: now - 1.day)
      log_catch(form_only, at: now - 2.days)
      log_catch(third, at: now - 1.day)
      log_catch(third, at: now - 2.days)
      log_catch(third, at: now - 3.days)
      log_catch(third, at: now - 4.days)

      stats = metrics.bite_mode_stats
      expect(stats[:share_pct]).to eq(14) # 1 of 7 = 14.28...
      expect(stats[:share_pct]).to be_an(Integer)
      expect(stats[:catches_per_active_angler]).to eq(2.3) # 7 / 3
    end

    it 'bite_mode_stats with no catches reports zero share' do
      log_catch(create(:user), at: now - 8.days, via: 'bite_mode')

      expect(metrics.bite_mode_stats).to eq(
        bite_catches: 0, all_catches: 0, share_pct: 0, bite_anglers: 0, catches_per_active_angler: 0.0
      )
    end

    it 'bite_mode_stats runs one query whatever the number of catches' do
      queries = 0
      counter = lambda do |*, payload|
        queries += 1 unless %w[SCHEMA TRANSACTION].include?(payload[:name])
      end
      create_list(:user, 4).each_with_index do |angler, i|
        log_catch(angler, at: now - i.days, via: i.even? ? 'bite_mode' : nil)
      end

      ActiveSupport::Notifications.subscribed(counter, 'sql.active_record') { metrics.bite_mode_stats }

      expect(queries).to be <= 2
    end
  end

  # What works here (S2F-062): anglers shown the panel and catches from its link.
  describe '#spot_patterns_stats' do
    include ActiveSupport::Testing::TimeHelpers

    let(:now) { Time.zone.local(2026, 12, 9, 12) }

    around { |example| travel_to(now) { example.run } }

    def shown(at, *traits)
      create(:user, *traits).tap { |angler| angler.update_column(:spot_patterns_seen_at, at) }
    end

    def log_catch(user, at:, via: nil)
      create(:catch, :spotless, user: user, created_at: at, logged_via: via)
    end

    it 'spot_patterns_stats counts shown anglers and link catches over 7 days, excluding test and house accounts' do
      logger = shown(now - 1.hour)
      edge = shown(now - 7.days)
      shown(now - 3.days)
      shown(now - 7.days - 1.second) # a second past the window
      create(:user) # never shown
      log_catch(logger, at: now - 1.hour, via: 'spot_patterns')
      log_catch(logger, at: now - 2.days, via: 'spot_patterns')
      log_catch(logger, at: now - 2.days, via: 'bite_mode')
      log_catch(logger, at: now - 2.days)
      log_catch(edge, at: now - 7.days, via: 'spot_patterns')
      log_catch(edge, at: now - 7.days - 1.second, via: 'spot_patterns')
      %i[smoke_test official founder].each do |trait|
        log_catch(shown(now - 1.hour, trait), at: now - 1.hour, via: 'spot_patterns')
      end

      expect(metrics.spot_patterns_stats).to eq(shown_anglers: 3, link_catches: 3, link_anglers: 2, link_pct: 67)
    end

    it 'spot_patterns_stats with nobody shown reports zero share' do
      shown(now - 8.days)
      log_catch(create(:user), at: now - 1.day, via: 'spot_patterns')

      stats = metrics.spot_patterns_stats
      expect(stats).to eq(shown_anglers: 0, link_catches: 1, link_anglers: 1, link_pct: 0)
      expect(stats[:link_pct]).to be_an(Integer)
    end

    it 'spot_patterns_stats rounds the share to a whole percent' do
      anglers = Array.new(3) { shown(now - 1.day) }
      log_catch(anglers.first, at: now - 1.day, via: 'spot_patterns')

      stats = metrics.spot_patterns_stats
      expect(stats[:link_pct]).to eq(33) # 1 of 3 = 33.3...
      expect(stats[:link_pct]).to be_an(Integer)
    end

    it 'spot_patterns_stats with nothing at all is all zeros' do
      expect(metrics.spot_patterns_stats).to eq(shown_anglers: 0, link_catches: 0, link_anglers: 0, link_pct: 0)
    end

    it 'spot_patterns_stats uses at most 2 queries' do
      queries = 0
      counter = lambda do |*, payload|
        queries += 1 unless %w[SCHEMA TRANSACTION].include?(payload[:name])
      end
      4.times do |i|
        angler = shown(now - i.days)
        log_catch(angler, at: now - i.days, via: i.even? ? 'spot_patterns' : nil)
      end

      ActiveSupport::Notifications.subscribed(counter, 'sql.active_record') { metrics.spot_patterns_stats }

      expect(queries).to be <= 2
    end
  end

  # Season review (S2F-241): anglers who opened their season page and catches from its link.
  describe '#season_review_stats' do
    include ActiveSupport::Testing::TimeHelpers
    include QueryCounter

    let(:now) { Time.zone.local(2026, 12, 30, 12) }

    around { |example| travel_to(now) { example.run } }

    def opened(at, *traits)
      create(:user, *traits).tap { |angler| angler.update_column(:season_review_seen_at, at) }
    end

    def log_catch(user, at:, via: 'season_review', **)
      create(:catch, :spotless, user: user, created_at: at, logged_via: via, **)
    end

    it 'season_review_stats counts openers and link catches over 28 days, excluding test and house accounts' do
      logger = opened(now - 1.hour)
      edge = opened(now - 28.days)
      opened(now - 20.days)
      opened(now - 28.days - 1.second) # a second past the window
      create(:user) # never opened it
      log_catch(logger, at: now - 1.hour)
      log_catch(logger, at: now - 20.days)
      [nil, 'bite_mode', 'spot_patterns', 'smart_form_kept'].each { |via| log_catch(logger, at: now - 1.day, via: via) }
      log_catch(edge, at: now - 28.days)
      log_catch(edge, at: now - 28.days - 1.second)
      %i[smoke_test official founder].each { |trait| log_catch(opened(now - 1.hour, trait), at: now - 1.hour) }

      expect(metrics.season_review_stats).to eq(opened_anglers: 3, link_catches: 3, link_anglers: 2, link_pct: 67)
      # The What works here figures keep their own marker and 7 days.
      expect(metrics.spot_patterns_stats).to include(link_catches: 1, link_anglers: 1)
    end

    it 'goes by when the catch was logged, never by its own date' do
      angler = opened(now - 1.day)
      log_catch(angler, at: now - 1.day, caught_at: now - 200.days)
      log_catch(angler, at: now - 40.days, caught_at: now - 1.day)

      expect(metrics.season_review_stats).to include(link_catches: 1, link_pct: 100)
    end

    it 'with nobody opening it reports 0%' do
      expect(metrics.season_review_stats).to eq(opened_anglers: 0, link_catches: 0, link_anglers: 0, link_pct: 0)

      opened(now - 29.days)
      log_catch(create(:user), at: now - 1.day)
      expect(metrics.season_review_stats).to eq(opened_anglers: 0, link_catches: 1, link_anglers: 1, link_pct: 0)
    end

    it 'shows the real percent when more anglers logged than opened it' do
      log_catch(opened(now - 1.day), at: now - 1.day)
      create_list(:user, 2).each { |angler| log_catch(angler, at: now - 2.days) }

      expect(metrics.season_review_stats).to eq(opened_anglers: 1, link_catches: 3, link_anglers: 3, link_pct: 300)
    end

    it 'uses at most 2 queries' do
      4.times { |i| log_catch(opened(now - i.days), at: now - i.days) }

      expect(count_queries { metrics.season_review_stats }).to be <= 2
    end
  end

  # My baits (S2F-251): openers of the page and the catches logged from its button.
  describe '#my_baits_stats' do
    include ActiveSupport::Testing::TimeHelpers
    include QueryCounter

    let(:now) { Time.zone.local(2026, 12, 30, 12) }

    around { |example| travel_to(now) { example.run } }

    def opened(at, *traits)
      create(:user, *traits).tap { |angler| angler.update_column(:my_baits_seen_at, at) }
    end

    def log_catch(user, at:, via: 'my_baits', **)
      create(:catch, :spotless, user: user, created_at: at, logged_via: via, **)
    end

    it 'my_baits_stats counts openers and link catches over 28 days, excluding test and house accounts' do
      logger = opened(now - 1.hour)
      edge = opened(now - 28.days)
      opened(now - 20.days)
      opened(now - 28.days - 1.second) # a second past the window
      create(:user) # never opened it
      log_catch(logger, at: now - 1.hour)
      log_catch(logger, at: now - 20.days)
      [nil, 'bite_mode', 'spot_patterns', 'season_review', 'smart_form_kept'].each do |via|
        log_catch(logger, at: now - 1.day, via: via)
      end
      log_catch(edge, at: now - 28.days)
      log_catch(edge, at: now - 28.days - 1.second)
      %i[smoke_test official founder].each { |trait| log_catch(opened(now - 1.hour, trait), at: now - 1.hour) }

      expect(metrics.my_baits_stats).to eq(opened_anglers: 3, link_catches: 3, link_anglers: 2, link_pct: 67)
      # The other links' figures keep their own marker.
      expect(metrics.spot_patterns_stats).to include(link_catches: 1, link_anglers: 1)
      expect(metrics.season_review_stats).to eq(opened_anglers: 0, link_catches: 1, link_anglers: 1, link_pct: 0)
    end

    it 'goes by when the catch was logged, never by its own date' do
      angler = opened(now - 1.day)
      log_catch(angler, at: now - 1.day, caught_at: now - 200.days)
      log_catch(angler, at: now - 40.days, caught_at: now - 1.day)

      expect(metrics.my_baits_stats).to include(link_catches: 1, link_pct: 100)
    end

    it 'my_baits_stats with nobody opening it reports 0%' do
      expect(metrics.my_baits_stats).to eq(opened_anglers: 0, link_catches: 0, link_anglers: 0, link_pct: 0)

      opened(now - 29.days)
      log_catch(create(:user), at: now - 1.day)
      expect(metrics.my_baits_stats).to eq(opened_anglers: 0, link_catches: 1, link_anglers: 1, link_pct: 0)
    end

    it 'shows the real percent when more anglers logged than opened it' do
      log_catch(opened(now - 1.day), at: now - 1.day)
      create_list(:user, 2).each { |angler| log_catch(angler, at: now - 2.days) }

      expect(metrics.my_baits_stats).to eq(opened_anglers: 1, link_catches: 3, link_anglers: 3, link_pct: 300)
    end

    it 'my_baits_stats uses at most 2 queries' do
      4.times { |i| log_catch(opened(now - i.days), at: now - i.days) }

      expect(count_queries { metrics.my_baits_stats }).to be <= 2
    end
  end

  # Trip forecast (S2F-082): anglers shown the forecast frame and the active ones among them.
  describe '#trip_forecast_stats' do
    include ActiveSupport::Testing::TimeHelpers

    let(:now) { Time.zone.local(2026, 12, 9, 12) }

    around { |example| travel_to(now) { example.run } }

    def shown(at, *traits)
      create(:user, *traits).tap { |angler| angler.update_column(:trip_forecast_seen_at, at) }
    end

    def log_catch(user, at:)
      create(:catch, :spotless, user: user, created_at: at)
    end

    def save_spot(user, at:)
      create(:spot, users: [user])
      UserSpot.where(user: user).update_all(created_at: at)
    end

    it 'trip_forecast_stats counts shown anglers and the active ones among them over 7 days, ' \
       'excluding test and house accounts' do
      catcher = shown(now - 1.hour)
      log_catch(catcher, at: now - 2.days)
      log_catch(catcher, at: now - 1.day) # two events, one angler
      saver = shown(now - 7.days) # on the edge: shown
      save_spot(saver, at: now - 7.days) # on the edge: active
      idle = shown(now - 3.days)
      log_catch(idle, at: now - 7.days - 1.second) # a second before the window
      save_spot(idle, at: now - 8.days)
      log_catch(shown(now - 7.days - 1.second), at: now - 1.day) # shown a second before the window
      log_catch(create(:user), at: now - 1.day) # active, never shown
      %i[smoke_test official founder].each do |trait|
        log_catch(shown(now - 1.hour, trait), at: now - 1.hour)
      end

      expect(metrics.trip_forecast_stats).to eq(shown_anglers: 3, active_shown_anglers: 2, active_pct: 67)
    end

    it 'trip_forecast_stats with nobody shown reports zero share' do
      log_catch(shown(now - 8.days), at: now - 1.day)
      log_catch(create(:user), at: now - 1.day)

      stats = metrics.trip_forecast_stats
      expect(stats).to eq(shown_anglers: 0, active_shown_anglers: 0, active_pct: 0)
      expect(stats[:active_pct]).to be_an(Integer)
    end

    it 'trip_forecast_stats rounds the share to a whole percent' do
      anglers = Array.new(3) { shown(now - 1.day) }
      log_catch(anglers.first, at: now - 1.day)
      save_spot(anglers.second, at: now - 1.day)

      stats = metrics.trip_forecast_stats
      expect(stats).to eq(shown_anglers: 3, active_shown_anglers: 2, active_pct: 67) # 2 of 3 = 66.6...
      expect(stats[:active_pct]).to be_an(Integer)
    end

    # QA (S2F-082): at the flag's admins stage only admins are shown the card,
    # so an admin is a real angler here, not a house account.
    it 'trip_forecast_stats counts an admin shown the forecast' do
      admin = shown(now - 1.hour, :admin)
      save_spot(admin, at: now - 1.hour)

      expect(metrics.trip_forecast_stats).to eq(shown_anglers: 1, active_shown_anglers: 1, active_pct: 100)
    end

    # QA (S2F-082): active means active in the window, whether before or after
    # the showing, and only shown anglers' events count towards it.
    it 'trip_forecast_stats counts activity earlier in the window than the showing' do
      angler = shown(now - 1.hour)
      log_catch(angler, at: now - 6.days)
      log_catch(create(:user, :official), at: now - 1.day)

      expect(metrics.trip_forecast_stats).to eq(shown_anglers: 1, active_shown_anglers: 1, active_pct: 100)
    end

    it 'trip_forecast_stats with nothing at all is all zeros' do
      expect(metrics.trip_forecast_stats).to eq(shown_anglers: 0, active_shown_anglers: 0, active_pct: 0)
    end

    it 'trip_forecast_stats uses at most 2 queries' do
      queries = 0
      counter = lambda do |*, payload|
        queries += 1 unless %w[SCHEMA TRANSACTION].include?(payload[:name])
      end
      4.times do |i|
        angler = shown(now - i.days)
        i.even? ? log_catch(angler, at: now - i.days) : save_spot(angler, at: now - i.days)
      end

      ActiveSupport::Notifications.subscribed(counter, 'sql.active_record') { metrics.trip_forecast_stats }

      expect(queries).to be <= 2
    end
  end

  # Light and moon (S2F-221): anglers shown the card on their own spot page, and
  # those who logged a catch there the next day by the spot's solar date.
  describe '#light_times_stats' do
    include ActiveSupport::Testing::TimeHelpers

    let(:now) { Time.utc(2026, 12, 9, 12) }
    let(:minnesota) { -94.42 }
    # Noon on the 5th by the sun in Minnesota.
    let(:showing) { Time.utc(2026, 12, 5, 18) }

    around { |example| travel_to(now) { example.run } }

    def shown(at = showing, long: minnesota, angler: create(:user))
      create(:spot, users: [angler], lat: 46.87, long: long).tap { |spot| mark(angler, spot, at) }
    end

    def mark(angler, spot, at)
      UserSpot.where(user: angler, spot: spot).update_all(light_times_seen_at: at)
    end

    def log_catch(spot, at:, angler: spot.users.first)
      create(:catch, user: angler, spot: spot, created_at: at)
    end

    def stats = metrics.light_times_stats

    it 'light_times_stats counts a catch at the shown spot on the next day only' do
      log_catch(shown, at: showing + 1.day)

      log_catch(shown, at: showing + 1.hour) # the same day
      log_catch(shown, at: showing + 2.days)
      log_catch(shown, at: showing - 1.day)
      elsewhere = shown
      log_catch(create(:spot, users: elsewhere.users, long: minnesota), at: showing + 1.day)
      shared = shown
      partner = create(:user)
      shared.users << partner
      log_catch(shared, at: showing + 1.day, angler: partner)

      expect(stats).to eq(shown_anglers: 6, next_day_anglers: 1, next_day_pct: 17) # 16.6...
      expect(stats[:next_day_pct]).to be_an(Integer)
    end

    it 'reads when the catch was logged, not the date the angler gave it' do
      create(:catch, user: (spot = shown).users.first, spot: spot,
                     created_at: showing + 2.days, caught_at: showing + 1.day)

      expect(stats).to include(shown_anglers: 1, next_day_anglers: 0)
    end

    it "judges the next day by the spot's longitude, not UTC" do
      # 02:00 UTC is still the evening before in Minnesota.
      evening = Time.utc(2026, 12, 6, 2)
      log_catch(shown(evening), at: Time.utc(2026, 12, 6, 14)) # the same UTC date, the next day there
      log_catch(shown(Time.utc(2026, 12, 5, 14)), at: evening) # the next UTC date, the same day there
      # 20:00 UTC is already the next morning in Tokyo.
      log_catch(shown(Time.utc(2026, 12, 5, 10), long: 139.69), at: Time.utc(2026, 12, 5, 20))

      expect(stats).to include(shown_anglers: 3, next_day_anglers: 2)
    end

    it 'the next day starts and ends at the solar midnight of the spot' do
      # At longitude -90 the sun is six hours behind UTC.
      midnight = Time.utc(2026, 12, 6, 6)
      log_catch(shown(long: -90), at: midnight - 1.second)
      expect(stats).to include(next_day_anglers: 0)

      log_catch(shown(long: -90), at: midnight)
      log_catch(shown(long: -90), at: midnight + 1.day - 1.second)
      log_catch(shown(long: -90), at: midnight + 1.day)
      expect(stats).to include(shown_anglers: 4, next_day_anglers: 2)
    end

    it 'counts an angler once across spots' do
      angler = create(:user)
      2.times { log_catch(shown(angler: angler), at: showing + 1.day) }
      shown(angler: angler)

      expect(stats).to eq(shown_anglers: 1, next_day_anglers: 1, next_day_pct: 100)
    end

    it 'counts showings from the last 7 days, and not spots never shown' do
      shown(now - 7.days)
      log_catch(shown(now - 7.days - 1.second), at: now - 6.days)
      log_catch(shown(nil), at: now - 1.day)

      expect(stats).to eq(shown_anglers: 1, next_day_anglers: 0, next_day_pct: 0)
    end

    it 'excludes test and house accounts' do
      shown
      %i[smoke_test official founder].each do |trait|
        log_catch(shown(angler: create(:user, trait)), at: showing + 1.day)
      end

      expect(stats).to eq(shown_anglers: 1, next_day_anglers: 0, next_day_pct: 0)
    end

    it 'leaves out deleted spots' do
      shown
      deleted = shown
      log_catch(deleted, at: showing + 1.day)
      deleted.update_column(:deleted_at, now)

      expect(stats).to eq(shown_anglers: 1, next_day_anglers: 0, next_day_pct: 0)
    end

    it 'a spot moved out of range does not break the panel' do
      # NaN cannot be stored: the ll_to_earth index on spots refuses it.
      [1e300, -1e300, 1e9, 180.01, -180.01].each do |long|
        moved = shown
        log_catch(moved, at: showing + 1.day)
        moved.update_column(:long, long)
      end
      # The very edges of the map still count.
      [180, -180].each { |long| log_catch(shown(long: long), at: showing + 1.day) }

      expect(stats).to eq(shown_anglers: 7, next_day_anglers: 2, next_day_pct: 29)
    end

    it 'with nobody shown reports 0%' do
      log_catch(create(:spot, users: [create(:user)]), at: now - 1.day)

      expect(stats).to eq(shown_anglers: 0, next_day_anglers: 0, next_day_pct: 0)
      expect(stats[:next_day_pct]).to be_an(Integer)
    end

    it 'uses at most 2 queries' do
      3.times { log_catch(shown, at: showing + 1.day) }
      queries = 0
      counter = lambda do |*, payload|
        queries += 1 unless %w[SCHEMA TRANSACTION].include?(payload[:name])
      end

      ActiveSupport::Notifications.subscribed(counter, 'sql.active_record') { stats }

      expect(queries).to be_between(1, 2)
    end
  end

  # Smart catch form (S2F-101): form catches saved with the prefill kept or changed.
  describe '#smart_catch_form_stats' do
    include ActiveSupport::Testing::TimeHelpers

    let(:now) { Time.zone.local(2026, 12, 9, 12) }

    around { |example| travel_to(now) { example.run } }

    def log_catch(user, at:, via: nil)
      create(:catch, :spotless, user: user, created_at: at, logged_via: via)
    end

    it 'smart_catch_form_stats counts prefilled and kept form catches over 7 days, excluding test and house accounts' do
      keeper, changer = create_list(:user, 2)
      log_catch(keeper, at: now - 1.hour, via: 'smart_form_kept')
      log_catch(keeper, at: now - 7.days, via: 'smart_form_kept') # on the edge: counted
      log_catch(keeper, at: now - 2.days, via: 'smart_form_changed')
      log_catch(keeper, at: now - 2.days, via: 'bite_mode')
      log_catch(keeper, at: now - 3.days)
      log_catch(changer, at: now - 4.days, via: 'smart_form_changed')
      log_catch(changer, at: now - 5.days, via: 'spot_patterns')
      # A second past the window, and an angler with nothing inside it.
      log_catch(changer, at: now - 7.days - 1.second, via: 'smart_form_kept')
      log_catch(create(:user), at: now - 8.days, via: 'smart_form_kept')
      [create(:user, :smoke_test), create(:user, :official), create(:user, :founder)].each do |excluded|
        log_catch(excluded, at: now - 1.hour, via: 'smart_form_kept')
        log_catch(excluded, at: now - 1.hour, via: 'smart_form_changed')
      end

      expect(metrics.smart_catch_form_stats).to eq(
        form_catches: 6, prefilled: 4, kept: 2, kept_pct: 50, catches_per_active_angler: 3.5
      )
    end

    it 'smart_catch_form_stats rounds the share to a whole percent and the rate to one decimal' do
      first, second, third = create_list(:user, 3)
      log_catch(first, at: now - 1.day, via: 'smart_form_kept')
      log_catch(first, at: now - 2.days, via: 'smart_form_changed')
      log_catch(second, at: now - 1.day, via: 'smart_form_changed')
      log_catch(second, at: now - 2.days)
      log_catch(third, at: now - 1.day, via: 'bite_mode')
      log_catch(third, at: now - 2.days, via: 'bite_mode')
      log_catch(third, at: now - 3.days)

      stats = metrics.smart_catch_form_stats
      expect(stats).to eq(form_catches: 5, prefilled: 3, kept: 1, kept_pct: 33, catches_per_active_angler: 2.3)
      expect(stats[:kept_pct]).to be_an(Integer) # 1 of 3 = 33.3...
    end

    it 'smart_catch_form_stats with no prefilled catches reports zero share' do
      angler = create(:user)
      log_catch(angler, at: now - 1.day)
      log_catch(angler, at: now - 2.days, via: 'bite_mode')
      log_catch(angler, at: now - 8.days, via: 'smart_form_kept')

      stats = metrics.smart_catch_form_stats
      expect(stats).to eq(form_catches: 1, prefilled: 0, kept: 0, kept_pct: 0, catches_per_active_angler: 2.0)
      expect(stats[:kept_pct]).to be_an(Integer)
    end

    it 'smart_catch_form_stats with nothing at all is all zeros' do
      expect(metrics.smart_catch_form_stats).to eq(
        form_catches: 0, prefilled: 0, kept: 0, kept_pct: 0, catches_per_active_angler: 0.0
      )
    end

    it 'smart_catch_form_stats uses one query' do
      queries = 0
      counter = lambda do |*, payload|
        queries += 1 unless %w[SCHEMA TRANSACTION].include?(payload[:name])
      end
      markers = [nil, 'smart_form_kept', 'smart_form_changed', 'bite_mode']
      create_list(:user, 4).zip(markers).each_with_index do |(angler, via), i|
        log_catch(angler, at: now - i.days, via: via)
      end

      ActiveSupport::Notifications.subscribed(counter, 'sql.active_record') { metrics.smart_catch_form_stats }

      expect(queries).to eq(1)
    end
  end

  # Bite reports (S2F-092): the bite report feature's own number on /admin.
  describe 'bite reports' do
    include ActiveSupport::Testing::TimeHelpers

    # Wednesday 9 December 2026, noon: this week started Monday 7 December.
    let(:now) { Time.zone.local(2026, 12, 9, 12) }
    let(:this_week) { Date.new(2026, 12, 7) }

    around { |example| travel_to(now) { example.run } }

    def post_bite_report(user, at:, ice: nil)
      create(:spot_report, user: user, spot: create(:spot, :public), created_at: at, ice_thickness_in: ice)
    end

    def count_queries(&)
      queries = 0
      counter = lambda do |*, payload|
        queries += 1 unless %w[SCHEMA TRANSACTION].include?(payload[:name])
      end
      ActiveSupport::Notifications.subscribed(counter, 'sql.active_record', &)
      queries
    end

    it 'bite_report_stats counts the last 7 days, anglers, ice and under review' do
      first, second = create_list(:user, 2)
      reported = post_bite_report(first, at: now - 1.hour, ice: 6.5)
      post_bite_report(first, at: now - 2.days)
      post_bite_report(first, at: now - 7.days, ice: 4) # on the edge: counted
      dismissed = post_bite_report(second, at: now - 3.days, ice: 3)
      create(:report, reportable: reported, user: create(:user))
      create(:report, reportable: dismissed, user: create(:user), status: :dismissed)
      # A second past the window, under review: not counted at all.
      old = post_bite_report(second, at: now - 7.days - 1.second)
      create(:report, reportable: old, user: create(:user))
      [create(:user, :smoke_test), create(:user, :official), create(:user, :founder)].each do |excluded|
        post_bite_report(excluded, at: now - 1.hour, ice: 2)
      end
      # Another feed item under review is not a bite report under review.
      create(:report, reportable: create(:post), user: create(:user))

      expect(metrics.bite_report_stats).to eq(reports: 4, anglers: 2, with_ice: 3, under_review: 1)
    end

    it 'bite_report_stats with no bite reports is all zeros' do
      expect(metrics.bite_report_stats).to eq(reports: 0, anglers: 0, with_ice: 0, under_review: 0)
    end

    it 'bite_reports_per_week returns every week, zero-filled' do
      angler = create(:user)
      post_bite_report(angler, at: now - 1.hour)
      post_bite_report(create(:user), at: now - 2.days)
      # Monday 00:00 belongs to the new week; Sunday 23:59 to the one before.
      post_bite_report(angler, at: this_week.in_time_zone)
      post_bite_report(angler, at: this_week.in_time_zone - 1.minute)
      post_bite_report(angler, at: now - 13.weeks)
      post_bite_report(create(:user, :official), at: now - 1.hour)

      series = metrics.bite_reports_per_week

      expect(series.keys).to eq(metrics.weekly_active_anglers.keys)
      expect(series.keys).to eq((0..11).map { |n| this_week - (11 - n).weeks })
      expect(series[this_week]).to eq(3)
      expect(series[this_week - 1.week]).to eq(1)
      expect(series.values.sum).to eq(4)
      expect(metrics.bite_reports_per_week(weeks: 2)).to eq(this_week - 1.week => 1, this_week => 3)
    end

    it 'bite_reports_per_week with no bite reports is zeros for every week' do
      expect(metrics.bite_reports_per_week.values).to eq([0] * 12)
    end

    it 'bite_report_stats is one query' do
      create_list(:user, 4).each_with_index do |angler, i|
        create(:report, reportable: post_bite_report(angler, at: now - i.days, ice: i + 1), user: create(:user))
      end

      expect(count_queries { metrics.bite_report_stats }).to eq(1)
    end

    it 'bite_reports_per_week is one query' do
      create_list(:user, 4).each_with_index { |angler, i| post_bite_report(angler, at: now - i.weeks) }

      expect(count_queries { metrics.bite_reports_per_week }).to eq(1)
    end

    # QA (S2F-092): a bite report reported twice is one report under review, not two,
    # and the other counts do not double either.
    it 'bite_report_stats counts a twice-reported bite report once (QA)' do
      reported = post_bite_report(create(:user), at: now - 1.hour, ice: 3)
      create_list(:report, 2, reportable: reported) { |report| report.user = create(:user) }
      kept = post_bite_report(create(:user), at: now - 2.hours)
      create(:report, reportable: kept, user: create(:user), status: :dismissed)

      expect(metrics.bite_report_stats).to eq(reports: 2, anglers: 2, with_ice: 1, under_review: 1)
    end

    # QA (S2F-092): a catch and a bite report in the same week are one active angler.
    it 'weekly_active_anglers counts an angler with a catch and a bite report once (QA)' do
      angler = create(:user)
      post_bite_report(angler, at: now - 1.hour)
      create(:catch, :spotless, user: angler, created_at: now - 2.hours, caught_at: now - 2.hours)

      expect(metrics.weekly_active_anglers[this_week]).to eq(1)
      expect(metrics.lapsed_anglers['Active (<30 days)']).to eq(1)
    end
  end

  # S2F-101 QA: rounding half up, not truncation, for both figures.
  describe '#smart_catch_form_stats rounding (QA)' do
    include ActiveSupport::Testing::TimeHelpers

    let(:now) { Time.zone.local(2026, 12, 9, 12) }

    around { |example| travel_to(now) { example.run } }

    it 'rounds 2 of 3 kept up to 67 and 5 catches over 3 anglers up to 1.7' do
      first, second, third = create_list(:user, 3)
      [[first, 'smart_form_kept'], [first, 'smart_form_kept'], [second, 'smart_form_changed'],
       [second, 'bite_mode'], [third, nil]].each_with_index do |(angler, via), i|
        create(:catch, :spotless, user: angler, created_at: now - (i + 1).hours, logged_via: via)
      end

      expect(metrics.smart_catch_form_stats).to eq(
        form_catches: 4, prefilled: 3, kept: 2, kept_pct: 67, catches_per_active_angler: 1.7
      )
    end
  end

  # Want to try (S2F-085): spots saved as places to try, now and over the last 7 days.
  describe '#want_to_try_stats' do
    include ActiveSupport::Testing::TimeHelpers

    let(:now) { Time.zone.local(2026, 12, 9, 12) }

    around { |example| travel_to(now) { example.run } }

    def save_spot(owners, at:, marked: false, **attrs)
      create(:spot, users: Array(owners), created_at: at, want_to_try: marked, **attrs)
    end

    def count_queries(&)
      queries = 0
      counter = lambda do |*, payload|
        queries += 1 unless %w[SCHEMA TRANSACTION].include?(payload[:name])
      end
      ActiveSupport::Notifications.subscribed(counter, 'sql.active_record', &)
      queries
    end

    it 'want_to_try_stats counts marked spots, their anglers and the 7-day share, excluding test and house accounts' do
      scout, other_scout, prover = create_list(:user, 3)
      save_spot(scout, at: now - 1.hour, marked: true)
      save_spot(scout, at: now - 7.days, marked: true) # on the edge: in the 7 days
      save_spot(scout, at: now - 20.days, marked: true) # marked now, saved before the window
      save_spot(other_scout, at: now - 7.days - 1.second, marked: true) # a second past the edge
      save_spot(prover, at: now - 2.days)
      save_spot(prover, at: now - 3.days)
      save_spot(prover, at: now - 30.days)
      # Soft-deleted spots are not counted, marked or not.
      save_spot(prover, at: now - 1.hour, marked: true, deleted_at: now - 1.minute)
      save_spot(prover, at: now - 1.hour, deleted_at: now - 1.minute)
      [create(:user, :smoke_test), create(:user, :official), create(:user, :founder)].each do |excluded|
        save_spot(excluded, at: now - 1.hour, marked: true)
        save_spot(excluded, at: now - 1.hour)
      end

      expect(metrics.want_to_try_stats).to eq(
        marked_spots: 4, marked_anglers: 2, saved_7d: 4, marked_7d: 2, marked_pct_7d: 50
      )
    end

    it 'want_to_try_stats counts a co-owned spot once' do
      first, second = create_list(:user, 2)
      save_spot([first, second], at: now - 1.day, marked: true)
      save_spot([first, second], at: now - 1.day)
      save_spot(first, at: now - 2.days)

      expect(metrics.want_to_try_stats).to eq(
        marked_spots: 1, marked_anglers: 2, saved_7d: 3, marked_7d: 1, marked_pct_7d: 33
      )
    end

    it 'want_to_try_stats rounds the share to a whole percent' do
      angler = create(:user)
      2.times { save_spot(angler, at: now - 1.day, marked: true) }
      save_spot(angler, at: now - 1.day)

      stats = metrics.want_to_try_stats
      expect(stats[:marked_pct_7d]).to eq(67) # 2 of 3 = 66.66...
      expect(stats[:marked_pct_7d]).to be_an(Integer)
    end

    it 'want_to_try_stats with no saves reports zero share' do
      save_spot(create(:user), at: now - 8.days, marked: true)

      expect(metrics.want_to_try_stats).to eq(
        marked_spots: 1, marked_anglers: 1, saved_7d: 0, marked_7d: 0, marked_pct_7d: 0
      )
    end

    it 'want_to_try_stats with no spots at all is all zeros' do
      expect(metrics.want_to_try_stats).to eq(
        marked_spots: 0, marked_anglers: 0, saved_7d: 0, marked_7d: 0, marked_pct_7d: 0
      )
    end

    it 'want_to_try_stats uses one query' do
      create_list(:user, 4).each_with_index do |angler, i|
        save_spot(angler, at: now - i.days, marked: i.even?)
      end

      expect(count_queries { metrics.want_to_try_stats }).to eq(1)
    end

    # QA (S2F-085): ownership is per angler, so a spot an excluded account
    # co-owns with a real angler still counts (once), for that angler only.
    it 'want_to_try_stats counts a spot co-owned by a real angler and an excluded account once, for the real angler' do
      real = create(:user)
      smoke = create(:user, :smoke_test)
      house = create(:user, :official)
      save_spot([real, smoke, house], at: now - 1.day, marked: true)
      save_spot([smoke, house], at: now - 1.day, marked: true) # only excluded owners: not counted

      expect(metrics.want_to_try_stats).to eq(
        marked_spots: 1, marked_anglers: 1, saved_7d: 1, marked_7d: 1, marked_pct_7d: 100
      )
    end

    # QA (S2F-085): "marked now" is the current state, and the 7-day window
    # moves with the clock.
    it 'want_to_try_stats drops an unmarked spot from marked now and a spot from the window once it is 7 days old' do
      angler = create(:user)
      spot = save_spot(angler, at: now - 6.days, marked: true)
      save_spot(angler, at: now - 6.days, marked: true)

      spot.update!(want_to_try: false)
      expect(metrics.want_to_try_stats).to eq(
        marked_spots: 1, marked_anglers: 1, saved_7d: 2, marked_7d: 1, marked_pct_7d: 50
      )

      travel 1.day + 1.second
      expect(described_class.new.want_to_try_stats).to eq(
        marked_spots: 1, marked_anglers: 1, saved_7d: 0, marked_7d: 0, marked_pct_7d: 0
      )
    end

    # QA (S2F-085): a half share rounds up, as Float#round does.
    it 'want_to_try_stats rounds a half share up' do
      angler = create(:user)
      save_spot(angler, at: now - 1.day, marked: true)
      7.times { save_spot(angler, at: now - 1.day) }

      expect(metrics.want_to_try_stats[:marked_pct_7d]).to eq(13) # 1 of 8 = 12.5
    end
  end

  describe '#blog_view_stats' do
    it 'lists the agentic page, the blog index and each published post with all-time and 7-day visitors' do
      post_record = BlogPost.published.first
      rows = [[post_record.slug, Time.zone.today, 'a'], [post_record.slug, 10.days.ago.to_date, 'b'],
              [BlogPageView::INDEX, Time.zone.today, 'c'], [BlogPageView::AGENTIC_FLOW, Time.zone.today, 'd']]
      BlogPageView.insert_all(rows.map do |page, on, digest|
        { page:, viewed_on: on, visitor_digest: digest * 64, created_at: Time.current }
      end)

      stats = described_class.new.blog_view_stats
      expect(stats.first).to eq(label: 'Agentic workflow page (/agentic-flow)', total: 21, last_7d: 1, shown: false)
      expect(stats.second).to eq(label: 'Blog index (/blog)', total: 1, last_7d: 1, shown: false)
      expect(stats.find { |row| row[:label] == post_record.title })
        .to eq(label: post_record.title, total: 2, last_7d: 1, shown: false)
      expect(stats.size).to eq(BlogPost.published.size + 2)
    end
  end

  describe '#blog_views_running_total' do
    let(:today) { Time.zone.today }

    def seed_views(rows)
      BlogPageView.insert_all(rows.map do |page, on, digest|
        { page:, viewed_on: on, visitor_digest: digest * 64, created_at: Time.current }
      end)
    end

    it 'adds views up day by day to today, flat on quiet days, ending on the table total' do
      seed_views([[BlogPost.published.first.slug, today - 3, 'a'], [BlogPageView::INDEX, today - 3, 'b'],
                  [BlogPageView::AGENTIC_FLOW, today - 1, 'c'], ['a-removed-post', today - 1, 'd']])

      metrics = described_class.new
      # From the 20 estimated for /agentic-flow before counting.
      expect(metrics.blog_views_running_total)
        .to eq(today - 3 => 22, today - 2 => 22, today - 1 => 23, today => 23)
      expect(metrics.blog_view_stats.sum { |row| row[:total] }).to eq(23)
    end

    it 'is empty before the first view' do
      expect(described_class.new.blog_views_running_total).to eq({})
    end
  end

  # Shared catch signups (S2F-164): accounts created from a shared catch link
  # (users.signup_source, S2F-163), and how many of them did anything since.
  describe '#catch_share_signup_stats' do
    include ActiveSupport::Testing::TimeHelpers

    let(:now) { Time.zone.local(2026, 12, 9, 12) }

    around { |example| travel_to(now) { example.run } }

    def signup(*traits, at: now - 1.day, source: 'catch_share', **attrs)
      create(:user, *traits, created_at: at, signup_source: source, **attrs)
    end

    def log_catch(user, at: now - 1.hour)
      create(:catch, :spotless, user: user, created_at: at)
    end

    def save_spot(user)
      UserSpot.create!(user: user, spot: create(:spot), created_at: now - 1.hour)
    end

    # On someone else's public spot, so the report brings no save with it.
    def post_bite_report(user)
      create(:spot_report, user: user, spot: create(:spot, :public), created_at: now - 1.hour)
    end

    it 'catch_share_signup_stats counts the week, the total and the active ones' do
      catcher = signup
      log_catch(catcher)
      log_catch(catcher)
      save_spot(catcher) # several events, one angler
      save_spot(signup(at: now - 7.days)) # the window's first instant is in
      post_bite_report(signup(at: now - 7.days - 1.second)) # a second earlier is not
      log_catch(signup(at: now - 60.days), at: now - 50.days) # active at any time counts
      signup # nothing since
      # Signups from anywhere else: only in the week's total, active or not.
      log_catch(signup(source: nil))
      signup(source: nil, at: now - 7.days)
      save_spot(signup(source: nil, at: now - 8.days))

      expect(metrics.catch_share_signup_stats).to eq(week: 3, all_week: 5, total: 5, active: 4)
    end

    it 'catch_share_signup_stats counts an account that is not confirmed yet' do
      signup(confirmed_at: nil)

      expect(metrics.catch_share_signup_stats).to eq(week: 1, all_week: 1, total: 1, active: 0)
    end

    it 'catch_share_signup_stats is all zeros with no signups' do
      expect(metrics.catch_share_signup_stats).to eq(week: 0, all_week: 0, total: 0, active: 0)
    end

    it 'catch_share_signup_stats leaves out smoke and official accounts' do
      log_catch(signup)
      %i[smoke_test official founder].each do |trait|
        excluded = signup(trait)
        log_catch(excluded)
        save_spot(excluded)
        post_bite_report(excluded)
      end

      expect(metrics.catch_share_signup_stats).to eq(week: 1, all_week: 1, total: 1, active: 1)
    end

    it 'catch_share_signup_stats uses at most 2 queries whatever the number of signups' do
      4.times { log_catch(signup) }
      queries = 0
      counter = lambda do |*, payload|
        queries += 1 unless %w[SCHEMA TRANSACTION].include?(payload[:name])
      end

      ActiveSupport::Notifications.subscribed(counter, 'sql.active_record') { metrics.catch_share_signup_stats }

      expect(queries).to be_between(1, 2)
    end
  end

  # Personal bests (S2F-153): the share of new form catches saved with a length
  # or weight, 7 days and by week, next to catches per angler who logged.
  describe 'personal bests' do
    include ActiveSupport::Testing::TimeHelpers

    # Wednesday 9 December 2026, noon: this week started Monday 7 December.
    let(:now) { Time.zone.local(2026, 12, 9, 12) }
    let(:this_week) { Date.new(2026, 12, 7) }
    let(:zeros) { { form_catches: 0, with_size: 0, with_size_pct: 0, catches_per_active_angler: 0.0 } }

    around { |example| travel_to(now) { example.run } }

    def log_catch(user, at:, via: nil, length: nil, weight: nil)
      create(:catch, :spotless, user: user, created_at: at, logged_via: via, length: length, weight: weight)
    end

    def count_queries(&)
      queries = 0
      counter = lambda do |*, payload|
        queries += 1 unless %w[SCHEMA TRANSACTION].include?(payload[:name])
      end
      ActiveSupport::Notifications.subscribed(counter, 'sql.active_record', &)
      queries
    end

    it 'personal_bests_stats counts form catches with a length or weight over 7 days, ' \
       'excluding test and house accounts' do
      first, second = create_list(:user, 2)
      log_catch(first, at: now - 1.hour, length: 20.5)
      log_catch(first, at: now - 7.days, via: 'smart_form_kept', weight: 3.2) # on the edge: counted
      log_catch(first, at: now - 2.days)
      log_catch(first, at: now - 2.days, via: 'bite_mode')
      log_catch(second, at: now - 4.days, via: 'spot_patterns', length: 18, weight: 2.5)
      log_catch(second, at: now - 5.days, via: 'smart_form_changed')
      log_catch(second, at: now - 6.days, via: 'bite_mode')
      # A second past the window, and an angler with nothing inside it.
      log_catch(second, at: now - 7.days - 1.second, length: 12)
      log_catch(create(:user), at: now - 8.days, weight: 1)
      [create(:user, :smoke_test), create(:user, :official), create(:user, :founder)].each do |excluded|
        log_catch(excluded, at: now - 1.hour, length: 30, weight: 9)
      end

      stats = metrics.personal_bests_stats
      expect(stats).to eq(form_catches: 5, with_size: 3, with_size_pct: 60, catches_per_active_angler: 3.5)
      expect(stats[:with_size_pct]).to be_an(Integer)
    end

    it 'personal_bests_stats rounds the share to a whole percent and the rate to one decimal' do
      first, second, third = create_list(:user, 3)
      log_catch(first, at: now - 1.hour, length: 10)
      log_catch(first, at: now - 2.hours, weight: 1)
      log_catch(second, at: now - 3.hours)
      log_catch(third, at: now - 4.hours, via: 'bite_mode')
      log_catch(third, at: now - 5.hours, via: 'bite_mode')

      expect(metrics.personal_bests_stats).to eq(
        form_catches: 3, with_size: 2, with_size_pct: 67, catches_per_active_angler: 1.7
      )
    end

    it 'personal_bests_stats with no catches reports zero share and 0.0 per angler' do
      log_catch(create(:user), at: now - 8.days, length: 10)
      expect(metrics.personal_bests_stats).to eq(zeros)

      # Only bite-mode taps: no form catches, so no share, but they still count per angler.
      log_catch(create(:user), at: now - 1.day, via: 'bite_mode')
      expect(metrics.personal_bests_stats).to eq(zeros.merge(catches_per_active_angler: 1.0))
    end

    it 'personal_bests_stats uses one query' do
      markers = [nil, 'smart_form_kept', 'spot_patterns', 'bite_mode']
      create_list(:user, 4).zip(markers).each_with_index do |(angler, via), i|
        log_catch(angler, at: now - i.days, via: via, length: i.even? ? 15 : nil)
      end

      expect(count_queries { metrics.personal_bests_stats }).to eq(1)
    end

    it 'personal_bests_per_week gives each of the last 12 weeks its share and catches per angler' do
      first, second = create_list(:user, 2)
      log_catch(first, at: now - 1.hour, length: 16)
      log_catch(first, at: now - 2.hours)
      # Monday 00:00 belongs to the new week; Sunday 23:59 to the one before.
      log_catch(first, at: this_week.in_time_zone, via: 'bite_mode')
      log_catch(second, at: now - 1.day, via: 'smart_form_kept', weight: 4)
      log_catch(second, at: this_week.in_time_zone - 1.minute, length: 11)
      log_catch(second, at: now - 3.weeks)
      log_catch(second, at: now - 3.weeks, via: 'bite_mode')
      log_catch(first, at: now - 13.weeks, length: 20)
      log_catch(create(:user, :official), at: now - 1.hour, length: 40)

      series = metrics.personal_bests_per_week

      expect(series.keys).to eq(metrics.weekly_active_anglers.keys)
      expect(series.keys).to eq((0..11).map { |n| this_week - (11 - n).weeks })
      expect(series[this_week]).to eq(form_catches: 3, with_size: 2, with_size_pct: 67, catches_per_active_angler: 2.0)
      expect(series[this_week - 1.week])
        .to eq(form_catches: 1, with_size: 1, with_size_pct: 100, catches_per_active_angler: 1.0)
      expect(series[this_week - 3.weeks])
        .to eq(form_catches: 1, with_size: 0, with_size_pct: 0, catches_per_active_angler: 2.0)
      expect(series.values.sum { |row| row[:form_catches] }).to eq(5)
      expect(metrics.personal_bests_per_week(weeks: 2).keys).to eq([this_week - 1.week, this_week])
    end

    it 'personal_bests_per_week shows a week with no catches as zeros' do
      log_catch(create(:user), at: now - 1.hour, length: 9)

      series = metrics.personal_bests_per_week

      expect(series[this_week - 1.week]).to eq(zeros)
      expect(series.except(this_week).values).to all(eq(zeros))
      expect(series[this_week]).to eq(form_catches: 1, with_size: 1, with_size_pct: 100, catches_per_active_angler: 1.0)
    end

    it 'personal_bests_per_week with no catches at all is zeros for every week' do
      expect(metrics.personal_bests_per_week.values).to eq([zeros] * 12)
    end

    it 'personal_bests_per_week runs at most four queries' do
      expect(count_queries { metrics.personal_bests_per_week }).to be <= 4
      create_list(:user, 5).each_with_index do |angler, i|
        log_catch(angler, at: now - i.weeks, via: i.odd? ? 'bite_mode' : nil, length: i.even? ? 15 : nil)
        log_catch(angler, at: now - i.weeks - 1.hour, weight: 2)
      end

      expect(count_queries { metrics.personal_bests_per_week }).to be <= 4
    end
  end

  # QA (S2F-153): independent checks the developer's examples leave open.
  describe 'personal bests, QA edges' do
    include ActiveSupport::Testing::TimeHelpers

    let(:now) { Time.zone.local(2026, 12, 9, 12) }
    let(:this_week) { Date.new(2026, 12, 7) }

    around { |example| travel_to(now) { example.run } }

    # No size unless given (the factory would otherwise fill one in).
    def log_catch(user, at:, via: nil, **attrs)
      create(:catch, :spotless, user: user, created_at: at, logged_via: via, length: nil, weight: nil, **attrs)
    end

    it 'leaves a bite-mode catch that carries a size out of both form catches and the sized count' do
      angler = create(:user)
      log_catch(angler, at: now - 1.hour, via: 'bite_mode', length: 14, weight: 2)
      log_catch(angler, at: now - 2.hours)

      expect(metrics.personal_bests_stats)
        .to eq(form_catches: 1, with_size: 0, with_size_pct: 0, catches_per_active_angler: 2.0)
      expect(metrics.personal_bests_per_week[this_week])
        .to eq(form_catches: 1, with_size: 0, with_size_pct: 0, catches_per_active_angler: 2.0)
    end

    it 'counts private and reported (hidden) catches: the population is every catch by a real angler' do
      angler = create(:user)
      log_catch(angler, at: now - 1.hour, length: 10, public: false)
      reported = log_catch(angler, at: now - 2.hours, weight: 3, public: true)
      create(:report, reportable: reported)

      expect(metrics.personal_bests_stats)
        .to eq(form_catches: 2, with_size: 2, with_size_pct: 100, catches_per_active_angler: 2.0)
    end

    it 'keys the 7-day window on created_at, not caught_at' do
      angler = create(:user)
      log_catch(angler, at: now - 1.hour, length: 10, caught_at: now - 30.days)
      log_catch(angler, at: now - 30.days, length: 10, caught_at: now - 1.hour)

      expect(metrics.personal_bests_stats)
        .to eq(form_catches: 1, with_size: 1, with_size_pct: 100, catches_per_active_angler: 1.0)
    end

    it 'counts an angler who logged in two weeks once in each week, and rounds the weekly share' do
      first, second, third = create_list(:user, 3)
      log_catch(first, at: now - 1.hour, length: 10)
      log_catch(first, at: now - 1.week, length: 10)
      log_catch(first, at: now - 1.week - 1.hour)
      log_catch(second, at: now - 1.week - 2.hours)
      log_catch(third, at: now - 1.week - 3.hours, via: 'bite_mode')

      series = metrics.personal_bests_per_week
      expect(series[this_week])
        .to eq(form_catches: 1, with_size: 1, with_size_pct: 100, catches_per_active_angler: 1.0)
      # 1 of 3 form catches sized -> 33%; 4 catches over 3 loggers -> 1.3.
      expect(series[this_week - 1.week])
        .to eq(form_catches: 3, with_size: 1, with_size_pct: 33, catches_per_active_angler: 1.3)
    end

    it 'includes the first instant of the oldest week and drops the minute before it' do
      oldest = (this_week - 11.weeks).in_time_zone
      angler = create(:user)
      log_catch(angler, at: oldest, length: 10)
      log_catch(angler, at: oldest - 1.minute, length: 10)

      series = metrics.personal_bests_per_week
      expect(series.keys.first).to eq(this_week - 11.weeks)
      expect(series[this_week - 11.weeks])
        .to eq(form_catches: 1, with_size: 1, with_size_pct: 100, catches_per_active_angler: 1.0)
      expect(series.values.sum { |row| row[:form_catches] }).to eq(1)
    end
  end

  # Catch times (S2F-230): catches from the form in the last 7 days, and how
  # many have a time zone.
  describe 'catch_time_stats' do
    include ActiveSupport::Testing::TimeHelpers

    let(:now) { Time.zone.local(2026, 12, 9, 12) }

    around { |example| travel_to(now) { example.run } }

    def log_catch(user, at: now - 1.hour, zone: nil, **attrs)
      create(:catch, :spotless, user: user, created_at: at, caught_at_zone: zone, **attrs)
    end

    it 'catch_time_stats counts form catches of 7 days and those with a zone, in one query' do
      angler = create(:user)
      log_catch(angler, zone: 'America/New_York')
      log_catch(angler, zone: 'America/Los_Angeles', at: now - 7.days, logged_via: 'smart_form_kept')
      log_catch(angler, logged_via: 'spot_patterns', caught_at: now - 1.year)
      # Not from the form, too old, or not a real angler's.
      log_catch(angler, zone: 'America/New_York', logged_via: 'bite_mode')
      log_catch(angler, zone: 'America/New_York', sent_late: true)
      log_catch(angler, zone: 'America/New_York', at: now - 7.days - 1.second)
      [create(:user, :smoke_test), create(:user, :official)].each { |house| log_catch(house, zone: 'America/New_York') }

      queries = []
      count = ->(*, payload) { queries << payload[:sql] unless payload[:name] == 'SCHEMA' }
      stats = ActiveSupport::Notifications.subscribed(count, 'sql.active_record') { metrics.catch_time_stats }

      expect(stats).to include(form: 3, form_zoned: 2, form_pct: 67)
      expect(queries.size).to eq(1)
    end

    # S2F-231: a late catch counts only as late, so the groups add up to all.
    it 'catch_time_stats counts each catch once' do
      angler = create(:user)
      zone = 'America/New_York'
      log_catch(angler, zone:)
      3.times { |i| log_catch(angler, logged_via: 'bite_mode', zone: (zone if i < 2)) }
      2.times { log_catch(angler, logged_via: 'bite_mode', sent_late: true, zone:) }
      4.times { |i| log_catch(angler, sent_late: true, zone: (zone if i.zero?)) }
      log_catch(angler, sent_late: true, zone:, at: now - 7.days)
      # Too old, or not a real angler's.
      [{ sent_late: true }, { logged_via: 'bite_mode' }].each do |attrs|
        log_catch(angler, zone:, at: now - 7.days - 1.second, **attrs)
        log_catch(create(:user, :smoke_test), zone:, **attrs)
      end

      stats = metrics.catch_time_stats
      expect(stats).to eq(form: 1, form_zoned: 1, form_pct: 100, bite: 3, bite_zoned: 2, late: 7, late_zoned: 4)
      expect(stats.values_at(:form, :bite, :late).sum).to eq(angler.catches.where(created_at: 7.days.ago..).count)
    end

    it 'catch_time_stats is all zeros with no form catches' do
      log_catch(create(:user), logged_via: 'bite_mode')
      expect(metrics.catch_time_stats)
        .to eq(form: 0, form_zoned: 0, form_pct: 0, bite: 1, bite_zoned: 0, late: 0, late_zoned: 0)
    end
  end

  # Catches sent late (S2F-204): catches the server marked sent_late, 7 days
  # and by week, the number behind offline_catch_queue.
  describe 'catches sent late' do
    include ActiveSupport::Testing::TimeHelpers

    # Wednesday 9 December 2026, noon: this week started Monday 7 December.
    let(:now) { Time.zone.local(2026, 12, 9, 12) }
    let(:this_week) { Date.new(2026, 12, 7) }

    around { |example| travel_to(now) { example.run } }

    def log_catch(user, at:, late: false, **attrs)
      create(:catch, :spotless, user: user, created_at: at, sent_late: late, **attrs)
    end

    def count_queries(&)
      queries = 0
      counter = lambda do |*, payload|
        queries += 1 unless %w[SCHEMA TRANSACTION].include?(payload[:name])
      end
      ActiveSupport::Notifications.subscribed(counter, 'sql.active_record', &)
      queries
    end

    def log_for_excluded_accounts
      [create(:user, :smoke_test), create(:user, :official), create(:user, :founder)].each do |excluded|
        log_catch(excluded, at: now - 1.hour, late: true)
        log_catch(excluded, at: now - 1.hour)
      end
    end

    it 'late_catch_stats counts marked catches over 7 days, excluding test and house accounts' do
      first, second, on_time = create_list(:user, 3)
      log_catch(first, at: now - 1.hour, late: true)
      log_catch(first, at: now - 2.days, late: true)
      log_catch(second, at: now - 7.days, late: true)
      4.times { |i| log_catch(on_time, at: now - i.days) }
      # A second past the 7 days: not counted, marked or not.
      log_catch(on_time, at: now - 7.days - 1.second, late: true)
      log_catch(on_time, at: now - 8.days)
      log_for_excluded_accounts

      stats = metrics.late_catch_stats
      expect(stats).to eq(late: 3, all_catches: 7, late_pct: 43, late_anglers: 2) # 3 of 7 = 42.86
      expect(stats[:late_pct]).to be_an(Integer)
    end

    it 'late_catch_stats is all zeros with no catches, and 0% when none was late' do
      expect(metrics.late_catch_stats).to eq(late: 0, all_catches: 0, late_pct: 0, late_anglers: 0)

      log_catch(create(:user), at: now - 1.hour)
      expect(metrics.late_catch_stats).to eq(late: 0, all_catches: 1, late_pct: 0, late_anglers: 0)
    end

    it 'goes by the sent_late mark and the arrival time, never by an old caught_at' do
      angler = create(:user)
      # Logged by hand a month after the fish: not late.
      log_catch(angler, at: now - 1.hour, caught_at: now - 30.days)
      # Arrived today for a fish of 10 days ago: late, and counted today.
      log_catch(angler, at: now - 2.hours, late: true, caught_at: now - 10.days)

      expect(metrics.late_catch_stats).to eq(late: 1, all_catches: 2, late_pct: 50, late_anglers: 1)
      series = metrics.late_catches_per_week
      expect(series[this_week]).to eq(late: 1, all_catches: 2)
      expect(series.except(this_week).values).to all(eq(late: 0, all_catches: 0))
    end

    it 'late_catches_per_week fills empty weeks with zeros' do
      angler = create(:user)
      log_catch(angler, at: this_week.in_time_zone, late: true)
      log_catch(angler, at: this_week.in_time_zone - 1.second)
      log_catch(angler, at: now - 3.weeks, late: true)
      log_catch(angler, at: now - 3.weeks)
      # The first instant of the oldest week counts, the minute before it does not.
      oldest = this_week - 11.weeks
      log_catch(angler, at: oldest.in_time_zone, late: true)
      log_catch(angler, at: oldest.in_time_zone - 1.minute, late: true)
      log_for_excluded_accounts

      series = metrics.late_catches_per_week
      expect(series.keys).to eq((0..11).map { |back| this_week - back.weeks }.reverse)
      expect(series.keys).to eq(metrics.weekly_active_anglers.keys)
      expect(series.reject { |_, row| row == { late: 0, all_catches: 0 } }).to eq(
        this_week => { late: 1, all_catches: 1 },
        this_week - 1.week => { late: 0, all_catches: 1 },
        this_week - 3.weeks => { late: 1, all_catches: 2 },
        oldest => { late: 1, all_catches: 1 }
      )
      expect(metrics.late_catches_per_week(weeks: 2).keys).to eq([this_week - 1.week, this_week])
    end

    it 'a late bite-mode catch counts in both panels' do
      angler = create(:user)
      log_catch(angler, at: now - 1.hour, late: true, logged_via: 'bite_mode')
      log_catch(angler, at: now - 2.hours)

      expect(metrics.bite_mode_stats).to include(bite_catches: 1, all_catches: 2, share_pct: 50)
      expect(metrics.late_catch_stats).to eq(late: 1, all_catches: 2, late_pct: 50, late_anglers: 1)
      expect(metrics.late_catches_per_week[this_week]).to eq(late: 1, all_catches: 2)
    end

    it 'late catch figures use a fixed number of queries' do
      expect(count_queries { metrics.late_catch_stats }).to eq(1)
      expect(count_queries { metrics.late_catches_per_week }).to eq(2)
      create_list(:user, 5).each_with_index do |angler, i|
        log_catch(angler, at: now - i.days, late: true)
        log_catch(angler, at: now - i.weeks, late: i.even?)
      end

      expect(count_queries { metrics.late_catch_stats }).to eq(1)
      expect(count_queries { metrics.late_catches_per_week }).to eq(2)
    end
  end
end
