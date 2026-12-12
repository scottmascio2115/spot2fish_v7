# frozen_string_literal: true

# Arranges Solid Queue's tables the way a running (or broken) queue leaves
# them, for specs about queue health. Include it and call the helpers; rows
# are rolled back with the example's transaction.
module QueueState
  # The four processes a healthy supervisor registers, all beating now.
  def register_queue_processes(heartbeat: Time.current, kinds: %w[Supervisor(async) Worker Dispatcher Scheduler])
    kinds.map do |kind|
      SolidQueue::Process.create!(kind: kind, name: "#{kind.downcase}-#{SecureRandom.hex(4)}", pid: 4242,
                                  hostname: 'spec', last_heartbeat_at: heartbeat)
    end
  end

  # A job row in the state Solid Queue would leave it in.
  def queue_job(state, job_class: 'QueueSmokeJob', at: Time.current)
    job = SolidQueue::Job.create!(queue_name: 'default', class_name: job_class, arguments: { 'arguments' => [] })
    job.ready_execution&.destroy!
    case state
    when :ready then SolidQueue::ReadyExecution.create!(job: job, queue_name: 'default', priority: 0, created_at: at)
    when :failed then SolidQueue::FailedExecution.create!(job: job, exception: RuntimeError.new('boom'), created_at: at)
    when :running
      process = SolidQueue::Process.create!(kind: 'Worker', name: "w-#{SecureRandom.hex(4)}", pid: 1, hostname: 'spec',
                                            last_heartbeat_at: Time.current)
      SolidQueue::ClaimedExecution.create!(job: job, process: process, created_at: at)
    end
    job
  end

  def recurring_task(key, schedule:, created_at: 1.week.ago, command: 'ThrottleLog.prune!')
    SolidQueue::RecurringTask.from_configuration(key, command: command, schedule: schedule).tap do |task|
      task.save!
      task.update_columns(created_at: created_at) # rubocop:disable Rails/SkipsModelValidations
    end
  end

  def recurring_run(task, at:)
    job = SolidQueue::Job.create!(queue_name: 'default', class_name: 'SolidQueue::RecurringJob',
                                  arguments: { 'arguments' => [] })
    SolidQueue::RecurringExecution.create!(job: job, task_key: task.key, run_at: at)
  end

  def solid_queue_active(active: true)
    allow(QueueHealth).to receive(:active?).and_return(active)
  end
end
