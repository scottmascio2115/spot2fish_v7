# frozen_string_literal: true

# Base class for every background job. In production jobs are stored in
# Postgres by Solid Queue and run by a supervisor inside the web process
# (config/puma.rb), so a queued job survives restarts and deploys.
#
# Nobody watches a failed-jobs table, so no job of ours is ever left in one:
#
#   * A transient error (the other side is briefly unreachable) is retried a
#     few times with a growing wait -- `retry_transient` below.
#   * Anything else, and a transient error that outlasts its retries, is
#     reported to Sentry and the job is dropped. Nothing retries forever.
#
# House rules:
#   * Pass ids and plain values, never records.
#   * Only retry what is safe to run twice. A job that emails or pushes may only
#     retry errors raised before anything was sent (see MAIL_TRANSIENT_ERRORS).
class ApplicationJob < ActiveJob::Base
  # SMTP failures that are certain to mean "nothing was sent": the connection
  # was never made, or the server refused with a 4xx "try again later". A read
  # timeout is deliberately absent -- the message may already have gone.
  MAIL_TRANSIENT_ERRORS = [
    Net::OpenTimeout, SocketError, Errno::ECONNREFUSED, Errno::EHOSTUNREACH, Errno::ENETUNREACH,
    Net::SMTPServerBusy
  ].freeze

  # Opt-in for idempotent jobs: if the process running the job is killed
  # outright (SIGKILL, out-of-memory), the job is put back on the queue once
  # instead of being reported and dropped -- see InterruptedJobRecovery. Leave
  # it off for anything that emails or pushes.
  class_attribute :recover_after_process_death, default: false

  # The last resort. Declared here, first, so that every handler a subclass
  # declares (`retry_on`, `discard_on`, `retry_transient`) is tried before it.
  discard_on(StandardError) { |job, error| job.report_dropped(error) }

  # Retries the given errors with a growing wait (about 3s, 18s, 83s...), then
  # reports the last one to Sentry and drops the job.
  def self.retry_transient(*errors, attempts: 4)
    retry_on(*errors, wait: :polynomially_longer, attempts: attempts) { |job, error| job.report_dropped(error) }
  end

  # Job arguments stay out of the log: "Enqueued ... with arguments" would
  # write an email address, a push notification's text or a comment into it.
  self.log_arguments = false

  # Arguments are left out on purpose: they can hold an email address. The
  # event is tagged with the job class and queue by SentryContext, from the
  # context sentry-rails keeps while a job runs.
  def report_dropped(error)
    Rails.logger.error("[jobs] Dropped #{self.class.name} (#{job_id}): #{error.class}: #{error.message}")
    Sentry.capture_exception(error, extra: { dropped_job: self.class.name, job_id: job_id, executions: executions })
  end
end
