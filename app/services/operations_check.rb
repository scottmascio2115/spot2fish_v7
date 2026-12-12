# frozen_string_literal: true

# The ten-minute look at what nobody is watching: the background queue, photo
# moderation and Skipper's global cap. Run by Solid Queue's scheduler
# (config/recurring.yml). What it finds goes to Sentry, where an agent can read
# it (docs/operations.md lists every alarm and what to do about it):
#
#   * Recurring tasks that missed their schedule (the process was restarting
#     when they were due) are run now, and that is reported as a warning.
#   * A queue that is not healthy (QueueHealth): one event, level error, or
#     warning when the only problem is failed jobs waiting in the failed table.
#   * Photos that moderation has given up on: one warning.
#   * Skipper usage at 80% of the global daily cap: SkipperDailyReport.
#   * A Sentry cron check-in on every run. If this task stops running (the
#     scheduler or the whole queue is down), the check-ins stop and Sentry
#     raises the alarm by itself: nothing in the app can report its own death.
#
# Everything sent is a count, an age in seconds, a job class name or a
# recurring task name. No job arguments, no user data.
class OperationsCheck
  CHECK_IN_SLUG = 'operations-check'
  INTERVAL_MINUTES = 10

  def self.call(now: Time.current)
    new(now).call
  end

  def initialize(now)
    @now = now
  end

  def call
    healthy = QueueHealth.active? ? queue_healthy? : true
    healthy = photos_screened? && healthy
    SkipperDailyReport.observe!(now: @now)
    check_in(healthy)
    healthy
  rescue StandardError => e
    check_in(false)
    raise e
  end

  private

  def queue_healthy?
    rerun_missed_recurring_tasks
    snapshot = QueueHealth.snapshot(now: @now)
    return true if snapshot.healthy?

    report_queue(snapshot)
    Rails.logger.error("[operations] queue unhealthy: #{snapshot.problems.join('; ')}")
    false
  end

  # Failed jobs alone are a warning: the queue itself still works.
  def report_queue(snapshot)
    only_failed_jobs = snapshot.supervisor_ok? && snapshot.backlog_ok? && snapshot.missed_recurring.empty?
    Sentry.capture_message(
      'Background queue is unhealthy',
      level: only_failed_jobs ? :warning : :error, fingerprint: %w[operations-check queue],
      tags: { alert: 'queue_health' },
      extra: { problems: snapshot.problems, failed_jobs_by_class: failed_jobs_by_class,
               waiting_jobs: snapshot.waiting_count }
    )
  end

  # Solid Queue does not make up for a run that was due while the process was
  # down. Every recurring task here is safe to run late, so run it now.
  def rerun_missed_recurring_tasks
    missed = QueueHealth.missed_recurring_tasks(now: @now)
    return if missed.empty?

    missed.each { |task| task.enqueue(at: @now) }
    keys = missed.map(&:key)
    Sentry.capture_message(
      'Recurring tasks missed their schedule and were run late',
      level: :warning, fingerprint: %w[operations-check recurring],
      tags: { alert: 'recurring_missed' }, extra: { tasks: keys }
    )
    Rails.logger.warn("[operations] ran missed recurring task(s) late: #{keys.join(', ')}")
  end

  def failed_jobs_by_class
    SolidQueue::FailedExecution.joins(:job).group('solid_queue_jobs.class_name').count
  end

  def photos_screened?
    abandoned = PhotoModerationSweep.abandoned.count
    return true if abandoned.zero?

    report_photos(abandoned)
    Rails.logger.warn("[operations] #{abandoned} photo(s) could not be screened after " \
                      "#{PhotoModerationSweep::MAX_ATTEMPTS} attempts")
    false
  end

  def report_photos(abandoned)
    Sentry.capture_message(
      'Photos could not be screened by moderation',
      level: :warning, fingerprint: %w[operations-check photo-moderation],
      tags: { alert: 'photo_moderation' },
      extra: { photos_given_up_on: abandoned, photos_waiting_for_the_sweep: PhotoModerationSweep.pending.count }
    )
  end

  def check_in(healthy)
    Sentry.capture_check_in(
      CHECK_IN_SLUG, healthy ? :ok : :error,
      monitor_config: Sentry::Cron::MonitorConfig.from_interval(INTERVAL_MINUTES, :minute, checkin_margin: 10)
    )
  end
end
