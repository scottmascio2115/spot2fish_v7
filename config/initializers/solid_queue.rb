# frozen_string_literal: true

# After a worker process is killed outright, Solid Queue marks the jobs it was
# running as failed and emits this notification. Re-queue the ones that are
# safe to run again (see InterruptedJobRecovery); the rest stay failed.
ActiveSupport::Notifications.subscribe('fail_many_claimed.solid_queue') do |event|
  InterruptedJobRecovery.call(job_ids: event.payload[:job_ids], error: event.payload[:error])
rescue StandardError => e
  # Never let recovery break the supervisor's own clean-up.
  Rails.error.report(e, handled: true)
end
