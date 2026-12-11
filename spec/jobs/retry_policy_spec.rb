# frozen_string_literal: true

require 'rails_helper'

# The durable queue makes automatic retries possible, which is exactly wrong for
# a job that emails or pushes: a retry after a half-finished delivery sends it
# twice. These jobs must fail once and stay failed (for a human to retry or
# discard). Guards against a `retry_on` creeping into them or ApplicationJob.
RSpec.describe 'Job retry policy', type: :job do
  delivery_failure = Class.new(StandardError)

  {
    UserWelcomeJob => [1],
    CommentNotificationJob => [1],
    FirstFollowerEmailJob => [1],
    ReportNotificationJob => ['Post', 1],
    AvatarModerationNotificationJob => [1],
    SendPushNotificationJob => [1, 'Title', 'Body', '/posts/1'],
    AddUserToTrip => [{ user_email: 'angler@example.com' }],
    TripSummaryKickoffJob => [1]
  }.each do |job_class, arguments|
    describe job_class do
      it 'is not retried when it fails' do
        allow_any_instance_of(job_class).to receive(:perform).and_raise(delivery_failure)

        expect { job_class.perform_now(*arguments) }.to raise_error(delivery_failure)
        expect(enqueued_jobs).to be_empty
      end

      it 'is not re-run after its worker process is killed' do
        expect(job_class.recover_after_process_death).to be(false)
      end
    end
  end

  [ModeratePhotoJob, GeocodeSpotJob, UnfurlLinkJob].each do |job_class|
    it "#{job_class} is re-run after its worker process is killed" do
      expect(job_class.recover_after_process_death).to be(true)
    end
  end

  it 'covers every job class in app/jobs' do
    covered = %w[
      UserWelcomeJob CommentNotificationJob FirstFollowerEmailJob ReportNotificationJob
      AvatarModerationNotificationJob SendPushNotificationJob AddUserToTrip TripSummaryKickoffJob
      ModeratePhotoJob GeocodeSpotJob UnfurlLinkJob
    ]
    defined = Rails.root.glob('app/jobs/*.rb').map { |file| file.basename('.rb').to_s.camelize } - ['ApplicationJob']

    expect(defined - covered).to be_empty, 'new job: decide its retry policy and add it to this spec'
  end
end
