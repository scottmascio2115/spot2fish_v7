# frozen_string_literal: true

require 'rails_helper'

# The ten-minute operations check, through the real Sentry SDK (only the
# transport is replaced): what it sends for each kind of trouble, that it
# re-runs a missed recurring task, and that nothing it sends describes a user.
RSpec.describe OperationsCheck, :sentry_capture do
  include QueueState
  include ActiveSupport::Testing::TimeHelpers

  let(:now) { Time.utc(2026, 12, 10, 9, 20) }

  # The real adapter, as in production: a re-run recurring task goes through
  # Solid Queue's own enqueue path. Untyped spec, so nothing forces the :test
  # adapter back in.
  around do |example|
    original = ActiveJob::Base.queue_adapter
    ActiveJob::Base.queue_adapter = :solid_queue
    travel_to(now) { example.run }
  ensure
    ActiveJob::Base.queue_adapter = original
  end

  def check_ins
    sentry_events.grep(Sentry::CheckInEvent).map { |event| sent(event) }
  end

  def messages
    sentry_error_events.grep_v(Sentry::CheckInEvent).map { |event| sent(event) }
  end

  describe 'a healthy queue' do
    before { register_queue_processes }

    it 'reports nothing and checks in ok' do
      expect(described_class.call).to be(true)

      expect(messages).to be_empty
      expect(check_ins.sole).to include('monitor_slug' => 'operations-check', 'status' => 'ok')
    end

    it 'tells Sentry how often to expect the check-in, so a silent queue raises the alarm there' do
      described_class.call

      expect(check_ins.sole['monitor_config']).to include('schedule' => { 'type' => 'interval', 'value' => 10,
                                                                         'unit' => 'minute' })
    end

    it 'matches the schedule in config/recurring.yml' do
      schedule = YAML.load_file(Rails.root.join('config/recurring.yml')).dig('production', 'operations_check')

      expect(schedule).to eq('command' => 'OperationsCheck.call', 'schedule' => '*/10 * * * *')
      expect(described_class::INTERVAL_MINUTES).to eq(10)
    end
  end

  describe 'a queue nobody is running' do
    it 'sends one error and checks in as failed' do
      expect(described_class.call).to be(false)

      event = messages.sole
      expect(event).to include('message' => 'Background queue is unhealthy', 'level' => 'error')
      expect(event['tags']).to include('alert' => 'queue_health')
      expect(event['fingerprint']).to eq(%w[operations-check queue])
      expect(event['extra']['problems']).to eq(['no Supervisor, Worker, Dispatcher, Scheduler process is registered'])
      expect(check_ins.sole).to include('status' => 'error')
    end
  end

  describe 'a job stuck in the queue' do
    before { register_queue_processes }

    it 'reports how long the oldest job has waited' do
      queue_job(:ready, at: 20.minutes.ago)

      described_class.call

      expect(messages.sole['level']).to eq('error')
      expect(messages.sole['extra']).to include('problems' => ['the oldest waiting job has waited 1200s'],
                                                'waiting_jobs' => 1)
    end

    it 'reports a job that has been running far too long' do
      queue_job(:running, at: 40.minutes.ago)

      described_class.call

      expect(messages.sole['extra']['problems']).to eq(['a job has been running for 2400s'])
    end
  end

  describe 'a failed job' do
    before { register_queue_processes }

    it 'is reported from the first one, as a warning naming the job class' do
      queue_job(:failed, job_class: 'ActiveStorage::AnalyzeJob')
      queue_job(:failed, job_class: 'ActiveStorage::AnalyzeJob')
      queue_job(:failed, job_class: 'UserWelcomeJob')

      expect(described_class.call).to be(false)

      event = messages.sole
      expect(event['level']).to eq('warning')
      expect(event['extra']).to include(
        'problems' => ['3 failed job(s) are waiting in the failed table'],
        'failed_jobs_by_class' => { 'ActiveStorage::AnalyzeJob' => 2, 'UserWelcomeJob' => 1 }
      )
    end

    it 'never sends the job\'s arguments or its error message' do
      job = SolidQueue::Job.create!(queue_name: 'default', class_name: 'UserWelcomeJob',
                                    arguments: { 'arguments' => ['private.person@example.com'] })
      job.ready_execution&.destroy!
      SolidQueue::FailedExecution.create!(job: job, exception: RuntimeError.new('550 no such user private.person'))

      described_class.call

      expect(everything_sent).not_to include('private.person')
    end
  end

  describe 'a recurring task that missed its schedule' do
    before { register_queue_processes }

    let!(:task) { recurring_task('prune_throttle_logs', schedule: 'every hour at minute 12') }

    it 'is run now, and that is reported as a warning naming the task' do
      recurring_run(task, at: Time.utc(2026, 12, 10, 8, 12))

      expect { described_class.call }.to change { SolidQueue::RecurringExecution.where(task_key: task.key).count }.by(1)

      expect(SolidQueue::RecurringExecution.where(task_key: task.key).maximum(:run_at)).to eq(now)
      expect(SolidQueue::Job.where(class_name: 'SolidQueue::RecurringJob').last.arguments['arguments'])
        .to eq(['ThrottleLog.prune!'])
      event = messages.sole
      expect(event).to include('message' => 'Recurring tasks missed their schedule and were run late',
                               'level' => 'warning')
      expect(event['extra']).to eq('tasks' => ['prune_throttle_logs'])
    end

    it 'leaves the queue healthy afterwards: the next check has nothing to re-run' do
      expect(described_class.call).to be(true)
      expect(check_ins.last).to include('status' => 'ok')

      expect { described_class.call }.not_to change(SolidQueue::RecurringExecution, :count)
      expect(messages.size).to eq(1)
    end

    it 'does not re-run a task that ran when it was due' do
      recurring_run(task, at: Time.utc(2026, 12, 10, 9, 12))

      expect { described_class.call }.not_to change(SolidQueue::RecurringExecution, :count)
      expect(messages).to be_empty
    end
  end

  describe 'photos moderation gave up on', :photo_moderation do
    before { register_queue_processes }

    it 'are reported as a warning with counts' do
      post = create(:post)
      post.photo.attach(io: StringIO.new('img'), filename: 'x.png', content_type: 'image/png')
      post.photo.blob.update_columns(created_at: 2.hours.ago) # rubocop:disable Rails/SkipsModelValidations
      PhotoModerationSweep::MAX_ATTEMPTS.times { PhotoScreening.record_failure(post.photo.blob.id) }

      expect(described_class.call).to be(false)

      event = messages.sole
      expect(event).to include('message' => 'Photos could not be screened by moderation', 'level' => 'warning')
      expect(event['extra']).to eq('photos_given_up_on' => 1, 'photos_waiting_for_the_sweep' => 0)
      expect(check_ins.sole).to include('status' => 'error')
    end
  end

  describe 'Skipper usage' do
    before { register_queue_processes }

    it 'is observed on every run: the cap alert goes out from here' do
      at = 2.hours.ago
      rows = Array.new(SkipperDailyReport.alert_threshold) do |i|
        { ip: "10.8.#{i / 250}.#{i % 250}", path: '/ai/fishing_guide', request_method: 'POST',
          timestamp: at, created_at: at, updated_at: at }
      end
      ThrottleLog.insert_all(rows) # rubocop:disable Rails/SkipsModelValidations

      described_class.call

      expect(messages.sole).to include('message' => 'Skipper usage has reached 80% of the global daily cap')
      expect(SkipperDailyReport.find_by(day: now.to_date).peak_global_prompts).to eq(800)
      expect(everything_sent).not_to match(/10\.8\.\d/)
    end
  end

  describe 'where Solid Queue is not running the jobs' do
    before { ActiveJob::Base.queue_adapter = :async }

    it 'skips the queue checks instead of reporting a queue that is not in use' do
      expect(described_class.call).to be(true)
      expect(messages).to be_empty
    end
  end

  it 'checks in as failed when the check itself breaks, and lets the error through' do
    allow(QueueHealth).to receive(:snapshot).and_raise(ActiveRecord::StatementInvalid, 'boom')

    expect { described_class.call }.to raise_error(ActiveRecord::StatementInvalid)
    expect(check_ins.sole).to include('status' => 'error')
  end
end
