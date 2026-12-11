# frozen_string_literal: true

# Base class for every background job. In production jobs are stored in
# Postgres by Solid Queue and survive restarts; a job that raises is kept as a
# failed execution (inspect/retry via SolidQueue::FailedExecution) instead of
# vanishing.
#
# House rules:
#   * Pass ids and plain values, never records.
#   * Nothing is retried unless the job says so. Declare `retry_on` only on jobs
#     that are safe to run twice; jobs that send an email or a push are NOT
#     (a retry after a half-finished delivery would send it again), so they
#     fail once and wait for a human.
class ApplicationJob < ActiveJob::Base
  # Opt-in for idempotent jobs: if the process running the job is killed
  # outright (SIGKILL, out-of-memory), Solid Queue marks the job failed rather
  # than re-running it. Jobs that set this are put back on the queue instead --
  # see InterruptedJobRecovery. Leave it off for anything that emails or pushes.
  class_attribute :recover_after_process_death, default: false
end
