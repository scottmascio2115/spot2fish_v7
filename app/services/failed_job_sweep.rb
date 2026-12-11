# frozen_string_literal: true

# Safety net so failed jobs can never pile up unseen. Our own jobs do not leave
# failed executions behind (ApplicationJob reports and drops; a killed worker's
# jobs go through InterruptedJobRecovery), but a few paths still can: Rails'
# own jobs (Active Storage analyze/purge), a job whose class no longer exists
# after a deploy, a non-StandardError.
#
# Run hourly by Solid Queue's scheduler (config/recurring.yml): failed
# executions older than KEEP_FOR are summarised in one Sentry message and
# deleted with their jobs. The wait leaves time to look at one in a console.
class FailedJobSweep
  KEEP_FOR = 1.day

  def self.call(now: Time.current)
    stale = SolidQueue::FailedExecution.where(created_at: ...(now - KEEP_FOR))
    counts = stale.joins(:job).group('solid_queue_jobs.class_name').count
    return 0 if counts.empty?

    Sentry.capture_message(
      "Dropped #{counts.values.sum} failed background job(s) left unhandled for over a day",
      level: :error, extra: { dropped_jobs: counts }
    )
    Rails.logger.error("[jobs] Dropped stale failed jobs: #{counts.inspect}")
    stale.includes(:job).find_each(&:discard)
    counts.values.sum
  end
end
