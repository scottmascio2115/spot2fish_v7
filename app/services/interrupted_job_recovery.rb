# frozen_string_literal: true

# Puts jobs back on the queue after the process running them died without a
# clean shutdown (SIGKILL, out-of-memory, a dyno that vanished).
#
# A graceful stop (SIGTERM on deploy/restart) needs none of this: Solid Queue
# hands in-flight jobs back to the queue itself. After a hard kill it instead
# marks them failed -- deliberately, in case the job is what killed the process
# -- and announces it with a `fail_many_claimed.solid_queue` notification
# (config/initializers/solid_queue.rb subscribes this class to it).
#
# Only jobs that opted in with `recover_after_process_death` are re-run, and each
# stored job at most MAX_RECOVERIES times, so a job that keeps killing its
# worker does not loop. Everything else (anything that emails or pushes, where
# a second run could send twice) is reported to Sentry and dropped, so nothing
# is left waiting in solid_queue_failed_executions for a human who isn't there.
class InterruptedJobRecovery
  MAX_RECOVERIES = 1
  COUNTER_KEY = 'process_death_recoveries'
  PROCESS_DEATH_ERRORS = %w[
    SolidQueue::Processes::ProcessExitError
    SolidQueue::Processes::ProcessPrunedError
    SolidQueue::Processes::ProcessMissingError
  ].freeze

  def self.call(job_ids:, error:)
    return unless PROCESS_DEATH_ERRORS.include?(error.class.name)

    SolidQueue::FailedExecution.includes(:job).where(job_id: job_ids).find_each do |failed_execution|
      new(failed_execution).recover
    end
  end

  def initialize(failed_execution)
    @failed_execution = failed_execution
    @job = failed_execution.job
  end

  def recover
    return drop unless recoverable?

    SolidQueue::Job.transaction do
      # Saved before the retry: `retry` locks (and so reloads) the failed
      # execution, which would drop an unsaved change to its job.
      @job.arguments[COUNTER_KEY] = recoveries + 1
      @job.save!
      @failed_execution.retry
    end
    Rails.logger.warn("[jobs] Re-queued #{@job.class_name} (job #{@job.id}) after its worker process died")
  end

  private

  def drop
    Rails.logger.error("[jobs] Dropped #{@job.class_name} (job #{@job.id}): its worker process died mid-run")
    Sentry.capture_message(
      "Dropped #{@job.class_name}: its worker process died while it was running",
      level: :error, extra: { dropped_job: @job.class_name, job_id: @job.active_job_id }
    )
    @failed_execution.discard
  end

  def recoverable?
    job_class = @job.class_name.safe_constantize
    return false unless job_class.respond_to?(:recover_after_process_death)

    job_class.recover_after_process_death && recoveries < MAX_RECOVERIES
  end

  def recoveries
    @job.arguments[COUNTER_KEY].to_i
  end
end
