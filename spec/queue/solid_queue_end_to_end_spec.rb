# frozen_string_literal: true

require 'rails_helper'

# Every other spec runs jobs on Active Job's :test adapter, which never touches
# the database. Production stores them in Solid Queue's tables and a Solid
# Queue worker runs them. This spec uses that real path for every job class:
# `perform_later` through the Solid Queue adapter, a row in the queue tables,
# then a real SolidQueue::Worker that claims and executes it.
#
# Untyped on purpose: a `type:` would include ActiveJob::TestHelper, which
# forces the :test adapter back in.
RSpec.describe 'Jobs through Solid Queue', :photo_moderation do
  include ActiveSupport::Testing::TimeHelpers

  around do |example|
    original = ActiveJob::Base.queue_adapter
    ActiveJob::Base.queue_adapter = :solid_queue
    example.run
  ensure
    ActiveJob::Base.queue_adapter = original
  end

  before do
    allow(Sentry).to receive(:capture_exception)
    allow(Sentry).to receive(:capture_message)
    ActionMailer::Base.deliveries.clear
  end

  let(:deliveries) { ActionMailer::Base.deliveries }

  # Runs a real worker on this thread until the ready queue is empty, then
  # waits for its thread pool to finish the claimed jobs.
  def work_off
    worker = SolidQueue::Worker.new(queues: '*', threads: 2, polling_interval: 0.01)
    worker.mode = :inline
    worker.start
  end

  def stored(job_class)
    SolidQueue::Job.where(class_name: job_class.name)
  end

  def expect_stored_then_run(job_class, *, **keywords)
    SolidQueue::Job.destroy_all
    job_class.perform_later(*, **keywords)

    job = stored(job_class).sole
    expect(job).to be_ready
    expect(job.finished_at).to be_nil

    work_off

    expect_finished_cleanly(job.reload)
  end

  def expect_finished_cleanly(job)
    expect(job.finished_at).to be_present
    expect(job.ready_execution).to be_nil
    expect(SolidQueue::FailedExecution.count).to eq(0)
    expect(SolidQueue::ClaimedExecution.count).to eq(0)
  end

  it 'uses the Solid Queue adapter, as production does' do
    expect(ApplicationJob.queue_adapter).to be_a(ActiveJob::QueueAdapters::SolidQueueAdapter)
    production = Rails.root.join('config/environments/production.rb').read
    expect(production).to include("ENV.fetch('ACTIVE_JOB_QUEUE_ADAPTER', 'solid_queue')")
  end

  describe 'each job class is stored, claimed and executed' do
    it 'UserWelcomeJob sends the welcome email' do
      user = create(:user)

      expect_stored_then_run(UserWelcomeJob, user.id)

      expect(deliveries.map(&:to)).to eq([[user.email]])
    end

    it 'CommentNotificationJob emails the post author' do
      author = create(:user)
      comment = create(:comment, commentable: create(:post, user: author))

      expect_stored_then_run(CommentNotificationJob, comment.id)

      expect(deliveries.map(&:to)).to eq([[author.email]])
    end

    it 'FirstFollowerEmailJob emails the followed angler' do
      follow = create(:follow)

      expect_stored_then_run(FirstFollowerEmailJob, follow.id)

      expect(deliveries.map(&:to)).to eq([[follow.followed.email]])
    end

    it 'ReportNotificationJob emails the author of the reported post' do
      post = create(:post)

      expect_stored_then_run(ReportNotificationJob, 'Post', post.id)

      expect(deliveries.map(&:to)).to eq([[post.user.email]])
    end

    it 'AvatarModerationNotificationJob emails the member' do
      user = create(:user)

      expect_stored_then_run(AvatarModerationNotificationJob, user.id)

      expect(deliveries.map(&:to)).to eq([[user.email]])
    end

    it 'SendPushNotificationJob pushes to the device with the arguments it was given' do
      device = create(:device_token)
      pushed = []
      connection = instance_double(Apnotic::Connection, close: nil)
      allow(connection).to receive(:push) do |notification|
        pushed << [notification.token, notification.alert, notification.custom_payload]
        instance_double(Apnotic::Response, ok?: true)
      end
      allow(SendPushNotificationJob).to receive_messages(configured?: true, build_connection: connection)
      allow(SendPushNotificationJob).to receive(:credentials).and_return(bundle_id: 'app.bundle')

      expect_stored_then_run(SendPushNotificationJob, device.user_id, 'Title', 'Body', '/posts/1')

      expect(pushed).to eq([[device.token, { title: 'Title', body: 'Body' }, { url: '/posts/1' }]])
    end

    it 'GeocodeSpotJob fills in the location, keyword argument included' do
      spot = create(:spot, city: 'Tampa', state: 'Florida', country: 'United States', lat: 47.6, long: -122.3)

      expect_stored_then_run(GeocodeSpotJob, spot.id, refresh: true)

      expect(spot.reload.city).to eq('Testville')
    end

    it 'UnfurlLinkJob stores the link card' do
      post = create(:post, link_url: 'https://example.com/article')
      post.update_columns(link_provider: 'web')
      allow(Resolv).to receive(:getaddresses).and_return(['93.184.216.34'])
      page = PublicPageFetcher::Page.new('https://example.com/article',
                                         '<html><head><title>Big Bass</title></head></html>')
      allow(PublicPageFetcher).to receive(:fetch).and_return(page)
      allow_any_instance_of(Post).to receive(:broadcast_update_to)

      expect_stored_then_run(UnfurlLinkJob, post.id)

      expect(post.reload.link_title).to eq('Big Bass')
    end

    it 'ModeratePhotoJob screens the uploaded photo and puts an unsafe one under review' do
      create(:user, :admin)
      unsafe = ContentModerationService::Result.new(flagged: [{ category: 'Sexual', severity: 6 }])
      service = instance_double(ContentModerationService, analyze_image: unsafe)
      allow(ContentModerationService).to receive(:new).and_return(service)
      post = create(:post)
      post.photo.attach(io: StringIO.new('img-bytes'), filename: 'x.png', content_type: 'image/png')

      expect_stored_then_run(ModeratePhotoJob, 'Post', post.id, 'photo')

      expect(service).to have_received(:analyze_image).with('img-bytes')
      expect(post.reload).to be_under_review
      # ...and the job it enqueues in turn went into the queue tables as well.
      expect(stored(ReportNotificationJob).sole.arguments['arguments']).to eq(['Post', post.id])
    end

    it 'ScrubPhotoLocationJob removes the position from a stored photo' do
      post = create(:post)
      post.photo.attach(io: Rails.root.join('spec/fixtures/files/gps.jpg').open, filename: 'gps.jpg',
                        content_type: 'image/jpeg')

      expect_stored_then_run(ScrubPhotoLocationJob, post.photo.blob.id)

      expect(PhotoMetadata.exif(post.photo.blob.reload.download)[:gps_entries]).to eq(0)
      followup = stored(DiscardPhotoVariantsJob).sole
      expect(followup.arguments['arguments']).to eq([post.photo.blob.id])
      expect(followup.scheduled_at).to be > Time.current
    end

    it 'DiscardPhotoVariantsJob removes the variant records of a re-scrubbed photo' do
      post = create(:post)
      post.photo.attach(io: Rails.root.join('spec/fixtures/files/gps.heic').open, filename: 'gps.heic',
                        content_type: 'image/heic')
      variant = post.photo.blob.variant_records.create!(variation_digest: 'recorded-during-the-scrub')

      expect_stored_then_run(DiscardPhotoVariantsJob, post.photo.blob.id)

      expect(ActiveStorage::VariantRecord.exists?(variant.id)).to be(false)
      expect(post.photo.blob.reload.key).to be_present
    end

    it 'QueueSmokeJob runs, pausing for no longer than its cap' do
      allow_any_instance_of(QueueSmokeJob).to receive(:sleep)

      expect_stored_then_run(QueueSmokeJob, 10_000)

      expect(QueueSmokeJob::MAX_PAUSE).to eq(60)
    end

    it 'ConnectNewAnglerJob makes the new angler follow the house accounts and the founder follow back' do
      founder = create(:user, :founder)
      guide = create(:user, :official)
      angler = create(:user)

      expect_stored_then_run(ConnectNewAnglerJob, angler.id)

      expect(angler.following).to contain_exactly(founder, guide)
      expect(angler.followers).to contain_exactly(founder)
    end

    it 'WinbackEmailJob sends the win-back recap to a lapsed angler, once' do
      travel_to(Time.utc(2026, 12, 13, 15, 5)) do
        angler = create(:user, created_at: 1.year.ago)
        create(:catch, :spotless, user: angler, created_at: 60.days.ago, caught_at: 60.days.ago)

        expect_stored_then_run(WinbackEmailJob)
        expect_stored_then_run(WinbackEmailJob)

        expect(deliveries.map(&:to)).to eq([[angler.email]])
        expect(angler.reload.winback_email_sent_at).to eq(Time.current)
      end
    end

    it 'TrophyBeatenNoticeJob claims the previous holder\'s daily cap' do
      freeze_time do
        fish = create(:fish)
        holder = create(:user)
        previous = create(:catch, :public, :with_photo, user: holder, fish: fish, length: 20, weight: nil)
        create(:catch, :public, :with_photo, fish: fish, length: 25, weight: nil)
        trophy = Trophy.find_by!(fish: fish, category: :length)

        expect_stored_then_run(TrophyBeatenNoticeJob, trophy.id, previous.id)

        expect(holder.reload.trophy_beaten_notified_at).to eq(Time.current)
        expect(Sentry).not_to have_received(:capture_exception)
      end
    end

    it 'covers every job class in app/jobs' do
      covered = %w[
        UserWelcomeJob CommentNotificationJob FirstFollowerEmailJob ReportNotificationJob
        AvatarModerationNotificationJob SendPushNotificationJob GeocodeSpotJob UnfurlLinkJob ModeratePhotoJob
        QueueSmokeJob ConnectNewAnglerJob WinbackEmailJob TrophyBeatenNoticeJob ScrubPhotoLocationJob
        DiscardPhotoVariantsJob
      ]
      defined = Rails.root.glob('app/jobs/*.rb').map { |file| file.basename('.rb').to_s.camelize } - ['ApplicationJob']

      expect(defined - covered).to be_empty, 'new job: run it through Solid Queue in this spec'
    end
  end

  describe 'the real enqueue paths' do
    it 'stores a photo moderation job when a photo is uploaded, after the file is in storage' do
      SolidQueue::Job.destroy_all
      post = create(:post)

      post.photo.attach(io: StringIO.new('img-bytes'), filename: 'x.png', content_type: 'image/png')

      job = stored(ModeratePhotoJob).sole
      expect(job.arguments['arguments']).to eq(['Post', post.id, 'photo'])
      expect(post.photo.blob.service.exist?(post.photo.blob.key)).to be(true)
    end

    it 'stores a location re-scrub when the upload-time scrub fails, after the file is in storage' do
      allow(PhotoLocationScrubber).to receive(:scrub_file!).and_raise(IOError)
      post = build(:post)
      post.photo = Rack::Test::UploadedFile.new(Rails.root.join('spec/fixtures/files/gps.jpg'), 'image/jpeg')
      SolidQueue::Job.destroy_all

      post.save!

      job = stored(ScrubPhotoLocationJob).sole
      expect(job.arguments['arguments']).to eq([post.photo.blob.id])
      expect(job).to be_ready
      expect(post.photo.blob.service.exist?(post.photo.blob.key)).to be(true)
    end

    it 'stores a geocode job when a spot is saved' do
      SolidQueue::Job.destroy_all

      spot = create(:spot, city: nil, state: nil, country: nil)

      expect(stored(GeocodeSpotJob).pluck(:arguments).map { |a| a['arguments'].first }).to include(spot.id)
    end

    it 'stores a beaten-record notice, 15 minutes out, when a catch takes another angler\'s record' do
      freeze_time do
        fish = create(:fish)
        previous = create(:catch, :public, :with_photo, fish: fish, length: 20, weight: nil)
        SolidQueue::Job.destroy_all

        create(:catch, :public, :with_photo, fish: fish, length: 25, weight: nil)

        job = stored(TrophyBeatenNoticeJob).sole
        expect(job.arguments['arguments']).to eq([Trophy.find_by!(fish: fish, category: :length).id, previous.id])
        expect(job).to be_scheduled
        expect(job.scheduled_at).to eq(TrophyBeatenNoticeJob::DELAY.from_now)
      end
    end

    it 'stores nothing when a trip is created (trip invites are off)' do
      SolidQueue::Job.destroy_all

      create(:trip)

      expect(SolidQueue::Job.count).to eq(0)
    end
  end

  describe 'a job that fails' do
    it 'is reported to Sentry and removed, leaving no failed execution behind' do
      allow(WelcomeEmailer).to receive(:send_welcome_email).and_raise(Net::SMTPAuthenticationError, 'bad credentials')

      expect_stored_then_run(UserWelcomeJob, create(:user).id)

      expect(Sentry).to have_received(:capture_exception)
        .with(an_instance_of(Net::SMTPAuthenticationError), extra: hash_including(dropped_job: 'UserWelcomeJob')).once
    end

    it 'is scheduled for a later retry, in the queue tables, on a transient error' do
      allow(WelcomeEmailer).to receive(:send_welcome_email).and_raise(Net::OpenTimeout)
      SolidQueue::Job.destroy_all
      UserWelcomeJob.perform_later(create(:user).id)

      work_off

      retry_job = stored(UserWelcomeJob).where(finished_at: nil).sole
      expect(retry_job).to be_scheduled
      expect(retry_job.scheduled_at).to be > Time.current
      expect(retry_job.arguments['executions']).to eq(1)
      expect(SolidQueue::FailedExecution.count).to eq(0)
      expect(Sentry).not_to have_received(:capture_exception)
    end

    it 'is discarded quietly when its record is gone' do
      expect_stored_then_run(UserWelcomeJob, -1)

      expect(Sentry).not_to have_received(:capture_exception)
    end
  end
end
