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
          post.photo.blob.update_columns(created_at: 2.hours.ago) # rubocop:disable Rails/SkipsModelValidations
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
end
