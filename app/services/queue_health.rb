# frozen_string_literal: true

# The state of the background queue (Solid Queue, run inside the web process),
# as numbers and names only: no job arguments, nothing about a user.
#
# One source for every place that asks "is the queue healthy?":
#   * GET /up/ready (Readiness), which turns it into ok/fail words;
#   * OperationsCheck, the ten-minute recurring task that reports it to Sentry;
#   * the admin dashboard, through AdminMetrics#queue_health.
#
# Thresholds, and why:
#   HEARTBEAT_MAX_AGE     Solid Queue processes beat every 60s. Three missed
#                         beats means the supervisor is gone or stuck; Solid
#                         Queue itself only prunes a silent process after 5
#                         minutes, which is too late to call a deploy healthy.
#   WAITING_MAX_AGE       A job normally starts within a second or two (the
#                         worker and dispatcher poll every second). One that
#                         has waited 5 minutes means nothing is working the
#                         queue, whatever the heartbeats say.
#   RUNNING_MAX_AGE       Every job here is short network I/O with timeouts of
#                         20s or less. One still claimed after 15 minutes is
#                         stuck.
#   FAILED_MAX            Our own jobs never leave a failed execution behind
#                         (ApplicationJob reports and drops), so any is worth
#                         a look and OperationsCheck reports the first one.
#                         Readiness only fails past this many, so one failed
#                         framework job cannot fail a deploy gate.
#   RECURRING_GRACE       A recurring run is recorded the second it is due, so
#                         one that is missing after 5 minutes was missed (the
#                         process was restarting). OperationsCheck re-runs it.
#   RECURRING_ALARM_GRACE Readiness waits longer, so a missed run that is about
#                         to be re-run does not page anyone; past this, the
#                         catch-up did not happen either.
class QueueHealth # rubocop:disable Metrics/ClassLength -- one place for every queue threshold and how it is measured
  HEARTBEAT_MAX_AGE = 3.minutes
  WAITING_MAX_AGE = 5.minutes
  RUNNING_MAX_AGE = 15.minutes
  FAILED_MAX = 10
  RECURRING_GRACE = 5.minutes
  RECURRING_ALARM_GRACE = 30.minutes
  REQUIRED_PROCESSES = %w[Supervisor Worker Dispatcher Scheduler].freeze

  # Ages are whole seconds, nil when there is nothing to measure.
  Snapshot = Struct.new(:missing_processes, :heartbeat_age, :waiting_count, :oldest_waiting_age,
                        :oldest_running_age, :failed_count, :missed_recurring, :overdue_recurring,
                        keyword_init: true) do
    def supervisor_ok?
      missing_processes.empty? && heartbeat_age.to_i <= HEARTBEAT_MAX_AGE
    end

    def backlog_ok?
      oldest_waiting_age.to_i <= WAITING_MAX_AGE && oldest_running_age.to_i <= RUNNING_MAX_AGE
    end

    def failed_ok?
      failed_count <= FAILED_MAX
    end

    def recurring_ok?
      overdue_recurring.empty?
    end

    def healthy?
      supervisor_ok? && backlog_ok? && failed_count.zero? && missed_recurring.empty?
    end

    # What is wrong, as short sentences made of numbers and task names.
    def problems
      [process_problem, waiting_problem, running_problem, failed_problem, recurring_problem].compact
    end

    private

    def process_problem
      return "no #{missing_processes.join(', ')} process is registered" if missing_processes.any?
      return if heartbeat_age.to_i <= HEARTBEAT_MAX_AGE

      "a queue process last sent a heartbeat #{heartbeat_age}s ago"
    end

    def waiting_problem
      "the oldest waiting job has waited #{oldest_waiting_age}s" if oldest_waiting_age.to_i > WAITING_MAX_AGE
    end

    def running_problem
      "a job has been running for #{oldest_running_age}s" if oldest_running_age.to_i > RUNNING_MAX_AGE
    end

    def failed_problem
      "#{failed_count} failed job(s) are waiting in the failed table" if failed_count.positive?
    end

    def recurring_problem
      "recurring task(s) missed their schedule: #{missed_recurring.join(', ')}" if missed_recurring.any?
    end
  end

  # False where another adapter runs the jobs (development, the test suite, or
  # production after the ACTIVE_JOB_QUEUE_ADAPTER rollback lever was pulled):
  # the Solid Queue tables then say nothing about the queue.
  def self.active?
    ActiveJob::Base.queue_adapter_name.to_s == 'solid_queue'
  end

  def self.snapshot(now: Time.current)
    new(now).snapshot
  end

  # Recurring tasks whose latest due run was never recorded.
  def self.missed_recurring_tasks(now: Time.current, grace: RECURRING_GRACE)
    new(now).missed_recurring_tasks(grace)
  end

  def initialize(now)
    @now = now
  end

  def snapshot
    heartbeats = freshest_heartbeats
    Snapshot.new(
      missing_processes: REQUIRED_PROCESSES - heartbeats.keys, heartbeat_age: age(heartbeats.values.min),
      failed_count: SolidQueue::FailedExecution.count,
      missed_recurring: missed_recurring_tasks(RECURRING_GRACE).map(&:key),
      overdue_recurring: missed_recurring_tasks(RECURRING_ALARM_GRACE).map(&:key), **backlog
    )
  end

  def backlog
    oldest_waiting = [SolidQueue::ReadyExecution.minimum(:created_at), overdue_scheduled.minimum(:scheduled_at)]
    {
      waiting_count: SolidQueue::ReadyExecution.count + overdue_scheduled.count,
      oldest_waiting_age: age(oldest_waiting.compact.min),
      oldest_running_age: age(SolidQueue::ClaimedExecution.minimum(:created_at))
    }
  end

  def missed_recurring_tasks(grace)
    last_runs = SolidQueue::RecurringExecution.group(:task_key).maximum(:run_at)
    recurring_tasks.select do |task|
      due = last_due(task, grace)
      # A task that first appeared after its last due time has not missed it.
      due && [last_runs[task.key], task.created_at].compact.max < due
    end
  end

  private

  def recurring_tasks
    @recurring_tasks ||= SolidQueue::RecurringTask.static.order(:key).to_a
  end

  # The most recent time the task was due, at least `grace` ago. A schedule
  # that names no time zone is read in Solid Queue's, as the scheduler does.
  def last_due(task, grace)
    schedule = Fugit.parse(task.schedule)
    return unless schedule.is_a?(Fugit::Cron)

    zone = SolidQueue.time_zone
    schedule = Fugit.parse("#{schedule.to_cron_s} #{zone}") if schedule.zone.nil? && zone.present?
    schedule.previous_time(@now - grace).to_t
  end

  # The latest heartbeat of each required kind of process that is registered.
  # The freshest one counts: after a crash the dead process's rows stay until
  # Solid Queue prunes them, next to the live ones of the process that replaced
  # it. "Supervisor(async)" and "Supervisor(fork)" both count as the supervisor.
  def freshest_heartbeats
    latest = SolidQueue::Process.group(:kind).maximum(:last_heartbeat_at)
    REQUIRED_PROCESSES.each_with_object({}) do |required, found|
      beats = latest.select { |kind, _| kind.start_with?(required) }.values.compact
      found[required] = beats.max if beats.any?
    end
  end

  # Due to run, but the dispatcher has not moved them to the ready table.
  def overdue_scheduled
    SolidQueue::ScheduledExecution.where(scheduled_at: ..@now)
  end

  def age(time)
    time && [(@now - time).round, 0].max
  end
end
