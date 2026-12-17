# frozen_string_literal: true

require 'rails_helper'

# Nobody watches a failed-jobs table, so every job must end one of three ways:
# done, retried a bounded number of times, or reported to Sentry and dropped.
# And a job that emails or pushes must never be re-run once something may have
# been sent. Guards both, for every job class in app/jobs.
RSpec.describe 'Job retry policy', type: :job do
  unexpected_failure = Class.new(StandardError)

  mail_jobs = {
    UserWelcomeJob => [1],
    CommentNotificationJob => [1],
    FirstFollowerEmailJob => [1],
    ReportNotificationJob => ['Post', 1],
    AvatarModerationNotificationJob => [1]
  }
  other_delivery_jobs = {
    AddUserToTrip => [{ user_email: 'angler@example.com' }],
    TripSummaryKickoffJob => [1],
    # Claims each member before delivery, so a re-run never double-sends, but
    # it emails: a failed run waits for tomorrow's scheduled run, not a retry.
    WinbackEmailJob => [],
    TrophyBeatenNoticeJob => [1, 1]
  }
  idempotent_jobs = [ModeratePhotoJob, GeocodeSpotJob, UnfurlLinkJob, QueueSmokeJob, ConnectNewAnglerJob]

  before { allow(Sentry).to receive(:capture_exception) }

  def fail_with(job_class, error)
    allow_any_instance_of(job_class).to receive(:perform).and_raise(error)
  end

  mail_jobs.merge(other_delivery_jobs).each do |job_class, arguments|
    describe job_class do
      it 'is reported to Sentry and dropped, not retried, on an unexpected error' do
        fail_with(job_class, unexpected_failure)

        expect { job_class.perform_now(*arguments) }.not_to raise_error

        expect(enqueued_jobs).to be_empty
        expect(Sentry).to have_received(:capture_exception)
          .with(an_instance_of(unexpected_failure), extra: hash_including(dropped_job: job_class.name)).once
      end

      it 'is not re-run when a delivery may already have gone out' do
        fail_with(job_class, Net::ReadTimeout)

        job_class.perform_now(*arguments)

        expect(enqueued_jobs).to be_empty
        expect(Sentry).to have_received(:capture_exception).once
      end

      it 'is not re-run after its worker process is killed' do
        expect(job_class.recover_after_process_death).to be(false)
      end
    end
  end

  mail_jobs.each do |job_class, arguments|
    describe job_class do
      ApplicationJob::MAIL_TRANSIENT_ERRORS.each do |error|
        it "is retried when the mail server could not be reached (#{error})" do
          fail_with(job_class, error.new('simulated'))

          expect { job_class.perform_now(*arguments) }.to have_enqueued_job(job_class).with(*arguments)
          expect(Sentry).not_to have_received(:capture_exception)
        end
      end

      it 'gives up after four attempts, reporting to Sentry once and leaving nothing queued' do
        attempts = 0
        allow_any_instance_of(job_class).to receive(:perform) do
          attempts += 1
          raise Net::OpenTimeout
        end

        perform_enqueued_jobs { job_class.perform_later(*arguments) }

        expect(attempts).to eq(4)
        expect(enqueued_jobs).to be_empty
        expect(Sentry).to have_received(:capture_exception)
          .with(an_instance_of(Net::OpenTimeout),
                extra: hash_including(dropped_job: job_class.name, executions: 4)).once
      end
    end
  end

  describe SendPushNotificationJob do
    it 'reports any error to Sentry and is never retried' do
      allow(described_class).to receive(:configured?).and_raise(unexpected_failure)

      expect { described_class.perform_now(1, 'Title', 'Body', '/posts/1') }.not_to raise_error

      expect(enqueued_jobs).to be_empty
      expect(Sentry).to have_received(:capture_exception).with(an_instance_of(unexpected_failure)).once
      expect(described_class.recover_after_process_death).to be(false)
    end
  end

  idempotent_jobs.each do |job_class|
    it "#{job_class} is re-run after its worker process is killed" do
      expect(job_class.recover_after_process_death).to be(true)
    end
  end

  it 'never leaves the email address in a job argument in the Sentry report' do
    # A stand-in for any job handed an email address: it fails, so ApplicationJob
    # drops it and reports to Sentry, and its arguments must stay out of the report.
    stub_const('InviteLikeJob', Class.new(ApplicationJob) do
      define_method(:perform) { |_params| raise unexpected_failure }
    end)

    InviteLikeJob.perform_now({ user_email: 'angler@example.com' })

    expect(Sentry).to have_received(:capture_exception) do |_error, extra:|
      expect(extra.to_s).not_to include('angler@example.com')
    end
  end

  it 'has no handler that retries without limit' do
    unlimited = Rails.root.glob('app/jobs/*.rb').select { |file| file.read.match?(/attempts:\s*:unlimited/) }

    expect(unlimited).to be_empty
  end

  it 'covers every job class in app/jobs' do
    covered = (mail_jobs.keys + other_delivery_jobs.keys + idempotent_jobs + [SendPushNotificationJob]).map(&:name)
    defined = Rails.root.glob('app/jobs/*.rb').map { |file| file.basename('.rb').to_s.camelize } - ['ApplicationJob']

    expect(defined - covered).to be_empty, 'new job: decide its retry policy and add it to this spec'
  end
end
