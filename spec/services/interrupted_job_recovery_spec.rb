# frozen_string_literal: true

require 'rails_helper'

# Exercises the real Solid Queue tables: a job is stored, claimed by a worker
# process, and that claim is then failed the way the supervisor does it when
# the worker dies without a clean shutdown.
RSpec.describe InterruptedJobRecovery do
  let(:worker) do
    SolidQueue::Process.register(kind: 'Worker', pid: 4242, name: "worker-#{SecureRandom.hex(4)}")
  end
  let(:process_death) { SolidQueue::Processes::ProcessPrunedError.new(10.minutes.ago) }

  before { allow(Sentry).to receive(:capture_message) }

  def store_and_claim(active_job)
    SolidQueue::Job.enqueue(active_job).tap do
      SolidQueue::ReadyExecution.claim('*', 10, worker.id)
    end
  end

  def kill_worker(error = process_death)
    worker.fail_all_claimed_executions_with(error)
  end

  it 're-queues an idempotent job whose worker process died' do
    job = store_and_claim(ModeratePhotoJob.new('Post', 1, 'photo'))
    expect(job.reload).to be_claimed

    kill_worker

    expect(job.reload).to be_ready
    expect(job).not_to be_failed
    expect(job.arguments['arguments']).to eq(['Post', 1, 'photo'])
  end

  it 'recovers every job that opted in' do
    jobs = [ModeratePhotoJob.new('Post', 1, 'photo'), GeocodeSpotJob.new(1, refresh: true), UnfurlLinkJob.new(1)]
           .map { |active_job| store_and_claim(active_job) }

    kill_worker

    expect(jobs.map { |job| job.reload.ready? }).to all(be(true))
  end

  # A second run could send a second email or push, and nobody is watching a
  # failed-jobs table, so these are reported and removed.
  it 'reports jobs that email or push to Sentry and drops them, leaving nothing failed' do
    jobs = [
      UserWelcomeJob.new(1), CommentNotificationJob.new(1), FirstFollowerEmailJob.new(1),
      ReportNotificationJob.new('Post', 1), AvatarModerationNotificationJob.new(1),
      SendPushNotificationJob.new(1, 'Title', 'Body', '/posts/1'),
      AddUserToTrip.new({ user_email: 'angler@example.com' }), TripSummaryKickoffJob.new(1)
    ].map { |active_job| store_and_claim(active_job) }

    kill_worker

    expect(SolidQueue::Job.where(id: jobs.map(&:id))).to be_empty
    expect(SolidQueue::FailedExecution.count).to eq(0)
    expect(Sentry).to have_received(:capture_message).exactly(jobs.size).times
    expect(Sentry).to have_received(:capture_message)
      .with('Dropped UserWelcomeJob: its worker process died while it was running',
            level: :error, extra: hash_including(dropped_job: 'UserWelcomeJob'))
  end

  it 'gives up on a job that takes its worker down again' do
    job = store_and_claim(ModeratePhotoJob.new('Post', 1, 'photo'))
    kill_worker
    SolidQueue::ReadyExecution.claim('*', 10, worker.id)
    expect(job.reload).to be_claimed

    kill_worker

    expect(SolidQueue::Job.where(id: job.id)).to be_empty
    expect(SolidQueue::FailedExecution.count).to eq(0)
    expect(Sentry).to have_received(:capture_message).with(/\ADropped ModeratePhotoJob/, any_args).once
  end

  it 'ignores claims failed for any other reason' do
    job = store_and_claim(ModeratePhotoJob.new('Post', 1, 'photo'))

    kill_worker(RuntimeError.new('not a process death'))

    expect(job.reload).to be_failed
  end
end
