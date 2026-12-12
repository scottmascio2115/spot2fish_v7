# frozen_string_literal: true

require 'rails_helper'

# QueueHealth reads Solid Queue's own tables, so the rows here are the real
# models in the states a running, stuck or dead queue leaves behind.
RSpec.describe QueueHealth do
  include QueueState
  include ActiveSupport::Testing::TimeHelpers

  let(:snapshot) { described_class.snapshot }

  describe '.active?' do
    it 'is true only when Solid Queue is the Active Job adapter' do
      original = ActiveJob::Base.queue_adapter
      ActiveJob::Base.queue_adapter = :solid_queue
      expect(described_class.active?).to be(true)
      ActiveJob::Base.queue_adapter = :async
      expect(described_class.active?).to be(false)
    ensure
      ActiveJob::Base.queue_adapter = original
    end
  end

  describe 'the supervisor' do
    it 'is not ok when no queue process is registered' do
      expect(snapshot.supervisor_ok?).to be(false)
      expect(snapshot.missing_processes).to eq(%w[Supervisor Worker Dispatcher Scheduler])
      expect(snapshot.problems).to include('no Supervisor, Worker, Dispatcher, Scheduler process is registered')
    end

    it 'is ok with a supervisor, worker, dispatcher and scheduler that beat recently' do
      register_queue_processes(heartbeat: 30.seconds.ago)

      expect(snapshot.supervisor_ok?).to be(true)
      expect(snapshot.heartbeat_age).to be_between(29, 32)
    end

    it 'counts the forked supervisor too' do
      register_queue_processes(kinds: %w[Supervisor(fork) Worker Dispatcher Scheduler])

      expect(snapshot.supervisor_ok?).to be(true)
    end

    it 'names the kind that is missing' do
      register_queue_processes(kinds: %w[Supervisor(async) Worker Dispatcher])

      expect(snapshot.supervisor_ok?).to be(false)
      expect(snapshot.missing_processes).to eq(%w[Scheduler])
    end

    it 'is not ok once the heartbeats are older than the threshold' do
      register_queue_processes(heartbeat: (described_class::HEARTBEAT_MAX_AGE + 30.seconds).ago)

      expect(snapshot.supervisor_ok?).to be(false)
      expect(snapshot.problems.first).to match(/last sent a heartbeat \d+s ago/)
    end

    it 'goes by the freshest process of each kind, so a crashed process waiting to be pruned does not count' do
      register_queue_processes(heartbeat: 4.minutes.ago)
      register_queue_processes(heartbeat: 5.seconds.ago)

      expect(snapshot.supervisor_ok?).to be(true)
    end

    it 'is not ok when one kind has only a stale process' do
      register_queue_processes(heartbeat: 5.seconds.ago, kinds: %w[Supervisor(async) Dispatcher Scheduler])
      register_queue_processes(heartbeat: 10.minutes.ago, kinds: %w[Worker])

      expect(snapshot.supervisor_ok?).to be(false)
    end
  end

  describe 'the backlog' do
    before { register_queue_processes }

    it 'is ok with an empty queue' do
      expect(snapshot).to have_attributes(backlog_ok?: true, waiting_count: 0, oldest_waiting_age: nil)
      expect(snapshot).to be_healthy
    end

    it 'is ok with a job that has only just been queued' do
      queue_job(:ready, at: 20.seconds.ago)

      expect(snapshot).to have_attributes(backlog_ok?: true, waiting_count: 1)
      expect(snapshot.oldest_waiting_age).to be_between(19, 22)
    end

    it 'is not ok when a job has waited past the threshold' do
      queue_job(:ready, at: (described_class::WAITING_MAX_AGE + 1.minute).ago)

      expect(snapshot.backlog_ok?).to be(false)
      expect(snapshot.problems).to include(a_string_matching(/oldest waiting job has waited \d+s/))
    end

    it 'counts a scheduled job the dispatcher never moved to the ready table' do
      job = SolidQueue::Job.create!(queue_name: 'default', class_name: 'QueueSmokeJob',
                                    arguments: { 'arguments' => [] }, scheduled_at: 10.minutes.ago)
      job.ready_execution&.destroy!
      SolidQueue::ScheduledExecution.find_or_create_by!(job: job) do |execution|
        execution.assign_attributes(queue_name: 'default', priority: 0, scheduled_at: 10.minutes.ago)
      end

      expect(snapshot.backlog_ok?).to be(false)
    end

    it 'does not count a job scheduled for later (a retry waiting its turn)' do
      job = SolidQueue::Job.create!(queue_name: 'default', class_name: 'QueueSmokeJob',
                                    arguments: { 'arguments' => [] }, scheduled_at: 1.hour.from_now)

      expect(job.scheduled_execution).to be_present
      expect(snapshot).to have_attributes(backlog_ok?: true, waiting_count: 0)
    end

    it 'is not ok when a job has been running past the threshold' do
      queue_job(:running, at: (described_class::RUNNING_MAX_AGE + 1.minute).ago)

      expect(snapshot.backlog_ok?).to be(false)
      expect(snapshot.problems).to include(a_string_matching(/a job has been running for \d+s/))
    end
  end

  describe 'failed jobs' do
    before { register_queue_processes }

    it 'makes the queue unhealthy from the first one, and names the count' do
      queue_job(:failed)

      expect(snapshot).to have_attributes(healthy?: false, failed_count: 1, failed_ok?: true)
      expect(snapshot.problems).to eq(['1 failed job(s) are waiting in the failed table'])
    end

    it 'only fails readiness past the threshold' do
      (described_class::FAILED_MAX + 1).times { queue_job(:failed) }

      expect(snapshot.failed_ok?).to be(false)
    end
  end

  describe 'recurring tasks' do
    let(:now) { Time.utc(2026, 12, 10, 9, 20) }

    before do
      travel_to now
      register_queue_processes
    end

    after { travel_back }

    it 'is on schedule when the last due run was recorded' do
      task = recurring_task('hourly', schedule: 'every hour at minute 12')
      recurring_run(task, at: Time.utc(2026, 12, 10, 9, 12))

      expect(snapshot).to have_attributes(missed_recurring: [], overdue_recurring: [], healthy?: true)
    end

    it 'gives a run that is only just due its grace' do
      task = recurring_task('hourly', schedule: 'every hour at minute 12')
      recurring_run(task, at: Time.utc(2026, 12, 10, 8, 12))
      travel_to Time.utc(2026, 12, 10, 9, 14)

      expect(described_class.snapshot.missed_recurring).to be_empty
    end

    it 'is missed when the last due run was never recorded' do
      task = recurring_task('hourly', schedule: 'every hour at minute 12')
      recurring_run(task, at: Time.utc(2026, 12, 10, 8, 12))

      expect(snapshot.missed_recurring).to eq(['hourly'])
      expect(snapshot.overdue_recurring).to be_empty
      expect(snapshot.problems).to eq(['recurring task(s) missed their schedule: hourly'])
    end

    it 'is overdue, failing readiness, once the longer grace has passed too' do
      task = recurring_task('hourly', schedule: 'every hour at minute 12')
      recurring_run(task, at: Time.utc(2026, 12, 10, 8, 12))
      travel_to Time.utc(2026, 12, 10, 9, 50)

      expect(described_class.snapshot).to have_attributes(overdue_recurring: ['hourly'], recurring_ok?: false)
    end

    it 'is missed when a task that has existed for a while has never run' do
      recurring_task('never', schedule: '*/10 * * * *')

      expect(snapshot.missed_recurring).to eq(['never'])
    end

    it 'is not missed when the task first appeared after its last due time (a deploy added it)' do
      recurring_task('new_daily', schedule: 'every day at 4:17am', created_at: now - 1.hour)

      expect(snapshot.missed_recurring).to be_empty
    end

    it 'reads a daily schedule in Solid Queue\'s time zone' do
      task = recurring_task('daily', schedule: 'every day at 4:17am')
      recurring_run(task, at: Time.utc(2026, 12, 10, 4, 17))

      expect(snapshot.missed_recurring).to be_empty

      SolidQueue::RecurringExecution.delete_all
      recurring_run(task, at: Time.utc(2026, 12, 9, 4, 17))

      expect(described_class.snapshot.missed_recurring).to eq(['daily'])
    end

    it 'understands every schedule in config/recurring.yml' do
      YAML.load_file(Rails.root.join('config/recurring.yml')).fetch('production').each do |key, options|
        recurring_task(key, schedule: options.fetch('schedule'), command: options.fetch('command'))
      end

      expect(described_class.snapshot.missed_recurring.size).to eq(SolidQueue::RecurringTask.count)
    end
  end

  it 'holds counts, ages and names only' do
    register_queue_processes
    queue_job(:failed, job_class: 'UserWelcomeJob')

    expect(snapshot.to_h.values.flatten.compact).to all(be_a(Integer).or(be_a(String)))
  end
end
