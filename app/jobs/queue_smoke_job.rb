# frozen_string_literal: true

# Does nothing, on purpose: it exists to prove the queue is being run. The
# queue-in-puma workflow (bin/ci-queue-in-puma) enqueues it against a
# production-mode Puma and checks that the supervisor inside Puma executes it,
# and -- with a pause -- that a job interrupted by a restart is handed back to
# the queue and finished by the next boot. `QueueSmokeJob.perform_later` from a
# console is the same check by hand: its row in solid_queue_jobs gets a
# `finished_at` within a second or two when the queue is healthy.
class QueueSmokeJob < ApplicationJob
  queue_as :default
  self.recover_after_process_death = true

  MAX_PAUSE = 60

  def perform(pause_seconds = 0)
    sleep(pause_seconds.to_f.clamp(0, MAX_PAUSE))
  end
end
