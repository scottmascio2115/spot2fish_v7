# frozen_string_literal: true

require 'rails_helper'

# Uses the real Solid Queue tables. A failed execution is what Solid Queue
# leaves behind when a job raises past every handler.
RSpec.describe FailedJobSweep do
  before { allow(Sentry).to receive(:capture_message) }

  def fail_job(active_job, at:)
    job = SolidQueue::Job.enqueue(active_job)
    job.ready_execution.destroy!
    SolidQueue::FailedExecution.create!(job: job, exception: RuntimeError.new('boom'), created_at: at)
    job
  end

  it 'reports failed jobs older than a day to Sentry in one message and deletes them' do
    old = [fail_job(GeocodeSpotJob.new(1), at: 25.hours.ago), fail_job(GeocodeSpotJob.new(2), at: 3.days.ago),
           fail_job(UnfurlLinkJob.new(1), at: 2.days.ago)]

    expect(described_class.call).to eq(3)

    expect(SolidQueue::FailedExecution.count).to eq(0)
    expect(SolidQueue::Job.where(id: old.map(&:id))).to be_empty
    expect(Sentry).to have_received(:capture_message)
      .with('Dropped 3 failed background job(s) left unhandled for over a day',
            level: :error, extra: { dropped_jobs: { 'GeocodeSpotJob' => 2, 'UnfurlLinkJob' => 1 } }).once
  end

  it 'leaves a recent failure alone so it can still be looked at' do
    recent = fail_job(GeocodeSpotJob.new(1), at: 23.hours.ago)

    expect(described_class.call).to eq(0)

    expect(recent.reload).to be_failed
    expect(Sentry).not_to have_received(:capture_message)
  end

  it 'never touches jobs that are waiting or running' do
    waiting = SolidQueue::Job.enqueue(GeocodeSpotJob.new(1))
    waiting.update_columns(created_at: 3.days.ago)

    described_class.call

    expect(waiting.reload).to be_ready
  end

  it 'is scheduled hourly in production' do
    tasks = YAML.load_file(Rails.root.join('config/recurring.yml')).fetch('production')

    expect(tasks.fetch('sweep_failed_jobs')).to include('command' => 'FailedJobSweep.call')
    expect(tasks.fetch('sweep_failed_jobs').fetch('schedule')).to include('every hour')
  end
end
