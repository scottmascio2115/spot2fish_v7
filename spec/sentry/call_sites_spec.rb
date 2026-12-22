# frozen_string_literal: true

require 'rails_helper'

# Every place the app calls the Sentry SDK itself, run through the real SDK so
# that each argument form in use (`extra:`, `tags:`, `level:`, a bare message)
# is known to be accepted and to land where it should in the payload.
RSpec.describe 'Sentry call sites', :sentry_capture do
  let(:error) { RuntimeError.new('call site probe') }

  # If this list changes, add an example below for the new call and update it.
  it 'are exactly the ones exercised in this file' do
    calls = Dir.glob('{app,lib,config}/**/*.{rb,rake,erb}', base: Rails.root).sort.flat_map do |path|
      Rails.root.join(path).readlines.grep_v(/^\s*#/).flat_map do |line|
        line.scan(/\b(?:Sentry\.[a-z_]+|Rails\.error\.[a-z_]+)/).map { |call| "#{path}: #{call}" }
      end
    end

    expect(calls).to eq([
                          'app/controllers/ai_controller.rb: Sentry.capture_exception',
                          'app/jobs/application_job.rb: Sentry.capture_exception',
                          'app/jobs/moderate_photo_job.rb: Sentry.capture_exception',
                          'app/jobs/moderate_photo_job.rb: Sentry.capture_exception',
                          'app/jobs/moderate_photo_job.rb: Sentry.capture_message',
                          'app/jobs/scrub_photo_location_job.rb: Sentry.capture_exception',
                          'app/jobs/send_push_notification_job.rb: Sentry.capture_exception',
                          'app/models/concerns/account_change_notices.rb: Sentry.capture_exception',
                          'app/models/concerns/uploaded_image.rb: Sentry.capture_exception',
                          'app/models/skipper_daily_report.rb: Sentry.capture_message',
                          'app/services/failed_job_sweep.rb: Sentry.capture_message',
                          'app/services/interrupted_job_recovery.rb: Sentry.capture_message',
                          'app/services/operations_check.rb: Sentry.capture_message',
                          'app/services/operations_check.rb: Sentry.capture_message',
                          'app/services/operations_check.rb: Sentry.capture_message',
                          'app/services/operations_check.rb: Sentry.capture_check_in',
                          'app/services/stored_photo_location_scrub.rb: Sentry.capture_exception',
                          'app/services/turnstile_verifier.rb: Sentry.capture_exception',
                          'config/initializers/sentry.rb: Sentry.init',
                          'config/initializers/sentry_context.rb: Sentry.configuration',
                          'config/initializers/sentry_context.rb: Sentry.initialized',
                          'config/initializers/solid_queue.rb: Rails.error.report',
                          'lib/cache_error_reporter.rb: Sentry.capture_exception'
                        ])
  end

  # The calls added with the operations signals are exercised through the real
  # SDK in their own specs: spec/services/operations_check_spec.rb (the three
  # messages and the cron check-in), spec/models/skipper_daily_report_spec.rb
  # (the cap alert) and spec/sentry/error_context_spec.rb (Skipper and
  # Turnstile failures, and the context every event carries).

  describe 'CacheErrorReporter (capture_exception with level, tags and extra)' do
    let(:redis_error) { Redis::CannotConnectError.new('Connection refused') }
    let(:clock) { [5_000.0] }

    before do
      CacheErrorReporter.reset!
      allow(CacheErrorReporter).to receive(:monotonic_now) { clock.first }
    end

    after { CacheErrorReporter.reset! }

    it 'sends a warning tagged with the cache method' do
      CacheErrorReporter.call(method: :increment, returning: nil, exception: redis_error)

      event = sent(sentry_error_events.sole)
      expect(event['level']).to eq('warning')
      expect(event['tags']).to eq('cache_method' => 'increment')
      expect(event['extra']).to eq('failures_not_reported_since_last_report' => 0)
      expect(event['exception']['values'].last).to include('type' => 'Redis::CannotConnectError')
    end

    it 'is rate limited: one event per interval, the next one carrying the swallowed count' do
      fail_read = lambda do
        # A new exception each time, as in a real outage (the SDK skips an
        # exception object it has already captured).
        CacheErrorReporter.call(method: :read, returning: nil, exception: Redis::CannotConnectError.new('refused'))
      end
      4.times { fail_read.call }
      expect(sentry_error_events.size).to eq(1)

      clock[0] += CacheErrorReporter::REPORT_INTERVAL + 1
      fail_read.call

      expect(sentry_error_events.size).to eq(2)
      expect(sent(sentry_error_events.last)['extra']).to eq('failures_not_reported_since_last_report' => 3)
    end

    it 'reports through the production cache store when Redis refuses the connection' do
      RealRedis.cache_store(RealRedis.closed_port_url).read('anything')

      event = sent(sentry_error_events.sole)
      expect(event['level']).to eq('warning')
      expect(event['tags']).to eq('cache_method' => 'read_entry')
      expect(event['exception']['values'].last['type']).to eq('Redis::CannotConnectError')
    end
  end

  describe 'ApplicationJob#report_dropped (capture_exception with extra)' do
    it 'sends the error with the job class, id and execution count, and no arguments' do
      # Eighteen digits: the payload is full of random ids and timestamps, and a
      # short number turns up in one of those by chance.
      job = GeocodeSpotJob.new(424_242_424_242_424_242)

      job.report_dropped(error)

      event = sent(sentry_error_events.sole)
      expect(event['extra']).to eq('dropped_job' => 'GeocodeSpotJob', 'job_id' => job.job_id, 'executions' => 0)
      expect(event['exception']['values'].last).to include('type' => 'RuntimeError',
                                                           'value' => a_string_including('call site probe'))
      expect(event['level']).to eq('error')
      expect(everything_sent).not_to include('424242424242424242')
    end
  end

  describe 'SendPushNotificationJob (bare capture_exception)' do
    it 'sends the error once and keeps the notification text out of it' do
      user = create(:user)
      create(:device_token, user: user, platform: 'ios')
      allow(SendPushNotificationJob).to receive(:configured?).and_return(true)
      allow_any_instance_of(SendPushNotificationJob).to receive(:push_all).and_raise(error)

      SendPushNotificationJob.perform_now(user.id, 'Private title 8841', 'Private body 8842')

      expect(sentry_error_events.size).to eq(1)
      expect(sent(sentry_error_events.sole)['exception']['values'].last).to include('type' => 'RuntimeError')
      expect(everything_sent).not_to include('Private title')
      expect(everything_sent).not_to include('Private body')
    end
  end

  describe 'AccountChangeNotices (capture_exception with extra)' do
    it 'sends the mail failure with the notice name and the user id, not the address' do
      user = create(:user, email: 'notice.target@example.com')
      allow(user).to receive(:devise_mailer).and_raise(Net::SMTPFatalError, 'mailbox unavailable')

      user.send(:deliver_account_change_notice, :password_change, [])

      event = sent(sentry_error_events.sole)
      expect(event['extra']).to eq('notification' => 'password_change', 'user_id' => user.id)
      expect(event['exception']['values'].last['type']).to eq('Net::SMTPFatalError')
      expect(everything_sent).not_to include('notice.target@example.com')
    end
  end

  describe 'UploadedImage.scrub_location (bare capture_exception)' do
    it 'sends the failure and nothing about the file' do
      upload = Rack::Test::UploadedFile.new(Rails.root.join('spec/fixtures/files/gps.jpg'), 'image/jpeg')
      allow(PhotoLocationScrubber).to receive(:scrub_file!).and_raise(error)

      UploadedImage.scrub_location(upload)

      expect(sent(sentry_error_events.sole)['exception']['values'].last).to include('type' => 'RuntimeError')
      expect(everything_sent).not_to include('gps.jpg')
    end
  end

  describe 'StoredPhotoLocationScrub (capture_exception with extra)' do
    it 'sends the failure with the blob id' do
      user = create(:user)
      user.avatar.attach(io: Rails.root.join('spec/fixtures/files/gps.jpg').open, filename: 'private name 7719.jpg',
                         content_type: 'image/jpeg')
      allow(PhotoLocationScrubber).to receive(:scrub).and_raise(error)

      result = StoredPhotoLocationScrub.new.call

      expect(result.failed).to eq(1)
      event = sent(sentry_error_events.sole)
      expect(event['extra']).to eq('blob_id' => user.avatar.blob.id)
      expect(event['exception']['values'].last).to include('type' => 'RuntimeError')
      expect(everything_sent).not_to include('private name')
    end
  end

  describe 'ScrubPhotoLocationJob (capture_exception with extra, after the last retry)' do
    include ActiveJob::TestHelper

    it 'sends the error with the blob id and nothing about the file' do
      user = create(:user)
      user.avatar.attach(io: Rails.root.join('spec/fixtures/files/gps.jpg').open, filename: 'private name 7719.jpg',
                         content_type: 'image/jpeg')
      blob = user.avatar.blob
      allow(StoredPhotoLocationScrub).to receive(:scrub_blob).and_raise(error)

      perform_enqueued_jobs { ScrubPhotoLocationJob.perform_later(blob.id) }

      event = sent(sentry_error_events.sole)
      expect(event['extra']).to eq('unscrubbed_photo_blob_id' => blob.id)
      expect(event['exception']['values'].last).to include('type' => 'RuntimeError')
      # Neither the filename nor the photo's bytes (whose EXIF names its GPS
      # fields) are in the event.
      expect(everything_sent).not_to include('private name', 'GPSLatitude', 'Exif')
    end
  end

  describe 'FailedJobSweep (capture_message with level and extra)' do
    it 'sends one error-level message with the per-class counts' do
      job = SolidQueue::Job.enqueue(GeocodeSpotJob.new(1))
      job.ready_execution.destroy!
      SolidQueue::FailedExecution.create!(job: job, exception: RuntimeError.new('boom'), created_at: 2.days.ago)

      FailedJobSweep.call

      event = sent(sentry_error_events.sole)
      expect(event['message']).to eq('Dropped 1 failed background job(s) left unhandled for over a day')
      expect(event['level']).to eq('error')
      expect(event['extra']).to eq('dropped_jobs' => { 'GeocodeSpotJob' => 1 })
    end
  end

  # These sit behind a killed worker process, an exhausted moderation retry and
  # a photo Azure refused for good; the calls are made here with the arguments
  # those sites pass.
  describe 'the remaining argument forms' do
    it 'capture_message(text, level: :error, extra: {...}) as in InterruptedJobRecovery' do
      Sentry.capture_message('Dropped GeocodeSpotJob: its worker process died while it was running',
                             level: :error, extra: { dropped_job: 'GeocodeSpotJob', job_id: 'abc-123' })

      event = sent(sentry_error_events.sole)
      expect(event).to include('message' => a_string_starting_with('Dropped GeocodeSpotJob'), 'level' => 'error')
      expect(event['extra']).to eq('dropped_job' => 'GeocodeSpotJob', 'job_id' => 'abc-123')
    end

    it 'capture_exception(error, extra: { unscreened_photo: ... }) as in ModeratePhotoJob' do
      Sentry.capture_exception(error, extra: { unscreened_photo: 'Post#12 photo' })

      expect(sent(sentry_error_events.sole)['extra']).to eq('unscreened_photo' => 'Post#12 photo')
    end

    it 'capture_exception(permanent error, extra: { unscreened_photo:, azure_* }) as in ModeratePhotoJob discard_on' do
      refused = ContentModerationService::PermanentError.new(
        'Content Safety request failed: status=400 code=InvalidRequestBody message=Image is too large.',
        status: 400, azure_code: 'InvalidRequestBody', azure_message: 'Image is too large.'
      )
      Sentry.capture_exception(refused, extra: { unscreened_photo: 'Post#12 photo', azure_status: refused.status,
                                                 azure_code: refused.azure_code, azure_message: refused.azure_message })

      event = sent(sentry_error_events.sole)
      expect(event['exception']['values'].last).to include('type' => 'ContentModerationService::PermanentError')
      expect(event['extra']).to eq('unscreened_photo' => 'Post#12 photo', 'azure_status' => 400,
                                   'azure_code' => 'InvalidRequestBody', 'azure_message' => 'Image is too large.')
    end

    it 'capture_message(text) as in ModeratePhotoJob' do
      Sentry.capture_message('Auto-purged unsafe User#7 avatar: sexual content')

      event = sent(sentry_error_events.sole)
      expect(event).to include('message' => 'Auto-purged unsafe User#7 avatar: sexual content', 'level' => 'error')
    end
  end

  # config/initializers/solid_queue.rb, and every gem that reports through the
  # Rails error reporter (Solid Queue's worker threads and recurring tasks).
  describe 'Rails.error (the sentry-rails error subscriber)' do
    it 'report(error, handled: true) is sent as a handled warning' do
      Rails.error.report(error, handled: true)

      event = sent(sentry_error_events.sole)
      expect(event['exception']['values'].last).to include('type' => 'RuntimeError',
                                                           'value' => a_string_including('call site probe'))
      expect(event['exception']['values'].last['mechanism']).to include('type' => 'rails', 'handled' => true)
      expect(event['level']).to eq('warning')
      expect(event['tags']).to include('handled' => true)
    end

    it 'handle { ... } swallows the error and sends it' do
      expect(Rails.error.handle { raise error }).to be_nil

      expect(sent(sentry_error_events.sole)['exception']['values'].last)
        .to include('value' => a_string_including('call site probe'))
    end

    it "report(error, handled: false), as Solid Queue's thread error hook calls it, is sent as an error" do
      SolidQueue.on_thread_error.call(error)

      event = sent(sentry_error_events.sole)
      expect(event['level']).to eq('error')
      expect(event['exception']['values'].last['mechanism']).to include('handled' => false)
    end

    it 'sends the same exception once, however many times it is reported' do
      Rails.error.report(error, handled: true)
      Rails.error.report(error, handled: false)
      Sentry.capture_exception(error)

      expect(sentry_error_events.size).to eq(1)
    end

    it 'sends only the shape of the context a caller passes' do
      Rails.error.report(error, handled: true, source: 'application.solid_queue',
                                context: { task: 'nightly angler@example.com', at: Time.utc(2026, 12, 11),
                                           position: [27.951234, -82.456789], attempt: 2 })

      event = sent(sentry_error_events.sole)
      expect(event['contexts']['rails.error']).to include('task' => '[Filtered]', 'at' => '2026-12-11T00:00:00Z',
                                                          'position' => '[Filtered]', 'attempt' => 2)
      expect(event['tags']).to include('source' => 'application.solid_queue')
      expect(everything_sent).not_to include('angler@example.com', '27.951234', '82.456789')
    end

    it 'still leaves cache store failures to CacheErrorReporter' do
      Rails.error.report(error, handled: true, source: 'redis_cache_store.active_support')

      expect(sentry_events).to be_empty
    end
  end
end
