# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ModeratePhotoJob, :photo_moderation, type: :job do
  subject(:run) { described_class.new.perform(record.class.name, record.id, attachment) }

  let(:unsafe) { ContentModerationService::Result.new(flagged: [{ category: 'Sexual', severity: 6 }]) }
  let(:safe)   { ContentModerationService::Result.new(flagged: []) }

  before do
    # Attaching a photo in a factory fires the after_commit enqueue; under the
    # :test queue adapter that (and the notification jobs) is recorded, not run,
    # so only the explicit call under test executes.
    allow(ContentModerationService).to receive(:configured?).and_return(true)
    allow(Sentry).to receive(:capture_message)
    allow(Sentry).to receive(:capture_exception)
  end

  def stub_service(result)
    service = instance_double(ContentModerationService, analyze_image: result)
    allow(ContentModerationService).to receive(:new).and_return(service)
  end

  def attach_image(record, name)
    record.public_send(name).attach(io: StringIO.new('img'), filename: 'x.png', content_type: 'image/png')
    record
  end

  describe 'a reportable record with an unsafe photo' do
    let(:attachment) { 'photo' }
    let!(:admin) { create(:user, :admin) }
    let(:record) { attach_image(create(:post), :photo) }

    it 'auto-files a system report that puts the content under review' do
      stub_service(unsafe)

      expect { run }.to change(Report.pending, :count).by(1)
      expect(record.reload).to be_under_review
      report = record.reports.pending.first
      expect(report.user).to eq(admin)
      expect(report.reason).to include('Sexual (6)')
    end

    it 'notifies the author once' do
      stub_service(unsafe)
      run
      expect(ReportNotificationJob).to have_been_enqueued.with('Post', record.id).exactly(:once)
    end

    it 'is idempotent — re-running does not duplicate the report' do
      stub_service(unsafe)
      run
      expect { described_class.new.perform('Post', record.id, 'photo') }
        .not_to change(Report, :count)
    end

    it 'does nothing when the photo is safe' do
      stub_service(safe)
      expect { run }.not_to change(Report, :count)
    end
  end

  describe 'a catch with an unsafe photo' do
    let(:attachment) { 'photo' }
    let!(:admin) { create(:user, :admin) }
    let(:record) { create(:catch, :with_photo) }

    it 'puts the catch under review' do
      stub_service(unsafe)
      expect { run }.to change(Report.pending, :count).by(1)
      expect(record.reload).to be_under_review
    end

    # The trophy card shows the photo, so a flagged photo cannot keep the record.
    context 'when the catch holds a trophy' do
      let(:fish) { create(:fish) }
      let(:record) { create(:catch, :public, :with_photo, fish: fish, length: 30, weight: nil) }
      let!(:runner_up) { create(:catch, :public, :with_photo, fish: fish, length: 20, weight: nil) }

      def holder
        Trophy.find_by(fish: fish, category: :length)&.catch
      end

      it 'passes the trophy to the next eligible catch while the photo is under review' do
        expect(record.trophies).to be_present
        stub_service(unsafe)

        run

        expect(holder).to eq(runner_up)
        expect(Trophy.visible.where(fish: fish).map(&:catch)).to eq([runner_up])
      end

      it 'leaves the trophy where it is when the photo is safe' do
        stub_service(safe)

        run

        expect(holder).to eq(record)
      end
    end
  end

  describe 'a user avatar (not reportable) that is unsafe' do
    let(:attachment) { 'avatar' }
    let(:record) { attach_image(create(:user), :avatar) }

    it 'purges the avatar and logs instead of filing a report' do
      stub_service(unsafe)
      expect { run }.not_to change(Report, :count)
      expect(Sentry).to have_received(:capture_message).with(/Auto-purged unsafe User/)
    end

    it 'emails the user that their avatar was removed' do
      stub_service(unsafe)
      run
      expect(AvatarModerationNotificationJob).to have_been_enqueued.with(record.id).exactly(:once)
    end

    it 'does not email when the avatar is safe' do
      stub_service(safe)
      run
      expect(AvatarModerationNotificationJob).not_to have_been_enqueued
    end
  end

  describe 'failing open' do
    let(:attachment) { 'photo' }
    let(:record) { attach_image(create(:post), :photo) }

    it 'does nothing when moderation is not configured' do
      allow(ContentModerationService).to receive(:configured?).and_return(false)
      expect(ContentModerationService).not_to receive(:new)
      expect { run }.not_to change(Report, :count)
    end

    def stub_failing_service(error, message = 'boom')
      service = instance_double(ContentModerationService)
      allow(service).to receive(:analyze_image).and_raise(error, message)
      allow(ContentModerationService).to receive(:new).and_return(service)
      service
    end

    it 'retries a moderation outage instead of giving up on the photo' do
      stub_failing_service(ContentModerationService::Error)
      record
      clear_enqueued_jobs

      expect { described_class.perform_now('Post', record.id, 'photo') }
        .to have_enqueued_job(described_class).with('Post', record.id, 'photo')
      expect(Report.count).to eq(0)
      expect(Sentry).not_to have_received(:capture_exception)
    end

    it 'retries a network failure reaching the moderation service' do
      stub_failing_service(Net::ReadTimeout)
      record
      clear_enqueued_jobs

      expect { described_class.perform_now('Post', record.id, 'photo') }
        .to have_enqueued_job(described_class).with('Post', record.id, 'photo')
    end

    it 'swallows a moderation outage and reports it to Sentry once the retries are used up' do
      service = stub_failing_service(ContentModerationService::Error)
      record
      clear_enqueued_jobs

      expect do
        perform_enqueued_jobs { described_class.perform_later('Post', record.id, 'photo') }
      end.not_to change(Report, :count)

      expect(service).to have_received(:analyze_image).exactly(described_class::ATTEMPTS).times
      expect(Sentry).to have_received(:capture_exception)
        .with(an_instance_of(ContentModerationService::Error), extra: { unscreened_photo: "Post##{record.id} photo" })
        .once
      expect(enqueued_jobs).to be_empty
    end

    it 'moderates the photo when a retry succeeds' do
      create(:user, :admin)
      service = instance_double(ContentModerationService)
      attempts = 0
      allow(service).to receive(:analyze_image) do
        attempts += 1
        raise ContentModerationService::Error, 'boom' if attempts == 1

        unsafe
      end
      allow(ContentModerationService).to receive(:new).and_return(service)
      record
      clear_enqueued_jobs

      perform_enqueued_jobs(only: described_class) { described_class.perform_later('Post', record.id, 'photo') }

      expect(record.reload).to be_under_review
      expect(Sentry).not_to have_received(:capture_exception)
    end

    it 'does nothing when the record was deleted' do
      expect { described_class.perform_now('Post', -1, 'photo') }.not_to raise_error
      expect(enqueued_jobs).to be_empty
    end
  end

  # The real service runs (it transcodes the photo); only Azure's HTTP answer
  # is faked, so the number of calls to Azure is what is counted.
  describe 'answers from Azure that retrying cannot change' do
    let(:attachment) { 'photo' }
    let!(:admin) { create(:user, :admin) }
    let(:record) { attach_real_image(create(:post), :photo) }
    let(:screening) { PhotoScreening.find_by(blob_id: record.photo.blob.id) }
    let(:azure_message) { "The image is not valid.\u0007 #{'y' * 250}" }

    def attach_real_image(record, name)
      record.public_send(name).attach(io: StringIO.new(TestImages.png), filename: 'x.png', content_type: 'image/png')
      record
    end

    def azure_answers(status, body = nil)
      body ||= { error: { code: 'InvalidRequestBody', message: azure_message } }.to_json
      response = instance_double(HTTParty::Response, success?: status < 300, code: status, body:)
      allow(ContentModerationService).to receive(:post).and_return(response)
    end

    def moderate(record)
      clear_enqueued_jobs
      perform_enqueued_jobs(only: described_class) { described_class.perform_later('Post', record.id, 'photo') }
    end

    # One `failed` row with one attempt, one Sentry event, no retry left
    # queued, and no verdict: not safe, not flagged, no report.
    def expect_one_failure_and_no_verdict
      expect(enqueued_jobs).to be_empty
      expect(screening).to have_attributes(status: 'failed', attempts: 1)
      expect_no_verdict
    end

    def expect_no_verdict
      expect(Sentry).to have_received(:capture_exception).once
      expect([record.reload.under_review?, Report.count]).to eq([false, 0])
    end

    it 'does not retry a 400 from Azure and records one failure' do
      azure_answers(400)
      record

      moderate(record)

      expect(ContentModerationService).to have_received(:post).once
      expect_one_failure_and_no_verdict
    end

    it 'does not retry any 4xx from Azure other than 429' do
      calls = Hash.new(0)
      [401, 403, 404, 413, 415].each do |status|
        response = instance_double(HTTParty::Response, success?: false, code: status, body: '')
        allow(ContentModerationService).to receive(:post) do
          calls[status] += 1
          response
        end
        photo_post = attach_real_image(create(:post), :photo)

        moderate(photo_post)

        expect(enqueued_jobs).to be_empty
        expect(PhotoScreening.find_by(blob_id: photo_post.photo.blob.id).attempts).to eq(1)
      end
      expect(calls).to eq(401 => 1, 403 => 1, 404 => 1, 413 => 1, 415 => 1)
    end

    it 'records an unreadable image as one failure without calling Azure' do
      allow(ContentModerationService).to receive(:post)
      photo_post = create(:post)
      photo_post.photo.attach(io: StringIO.new('not an image'), filename: 'x.png', content_type: 'image/png')
      record = photo_post

      moderate(record)

      expect(ContentModerationService).not_to have_received(:post)
      expect(enqueued_jobs).to be_empty
      expect(PhotoScreening.find_by(blob_id: record.photo.blob.id)).to have_attributes(status: 'failed', attempts: 1)
      expect(Sentry).to have_received(:capture_exception).once
      expect(record.reload).not_to be_under_review
    end

    it 'records a safe verdict for a decodable PNG upload (sample.png)' do
      azure_answers(200, { categoriesAnalysis: [] }.to_json)
      photo_post = create(:post)
      photo_post.photo.attach(io: file_fixture('sample.png').open, filename: 'sample.png', content_type: 'image/png')

      moderate(photo_post)

      expect(ContentModerationService).to have_received(:post).once
      expect(PhotoScreening.find_by(blob_id: photo_post.photo.blob.id)).to have_attributes(status: 'safe')
      expect(Sentry).not_to have_received(:capture_exception)
      expect(Sentry).not_to have_received(:capture_message)
      expect([photo_post.reload.under_review?, Report.count]).to eq([false, 0])
    end

    it 'records a PNG with a valid header but broken image data (corrupt.png) as one failure without calling Azure' do
      allow(ContentModerationService).to receive(:post)
      photo_post = create(:post)
      photo_post.photo.attach(io: file_fixture('corrupt.png').open, filename: 'corrupt.png', content_type: 'image/png')

      moderate(photo_post)

      expect(ContentModerationService).not_to have_received(:post)
      expect(enqueued_jobs).to be_empty
      expect(PhotoScreening.find_by(blob_id: photo_post.photo.blob.id))
        .to have_attributes(status: 'failed', attempts: 1)
      expect(Sentry).to have_received(:capture_exception).once
      expect(photo_post.reload).not_to be_under_review
      expect(PhotoScreening.where(blob_id: photo_post.photo.blob.id, status: 'safe')).not_to exist
    end

    it 'retries a 429 from Azure' do
      azure_answers(429)
      record

      moderate(record)

      expect(ContentModerationService).to have_received(:post).exactly(described_class::ATTEMPTS).times
      expect_one_failure_and_no_verdict
      expect(Sentry).to have_received(:capture_exception)
        .with(an_instance_of(ContentModerationService::Error), extra: { unscreened_photo: "Post##{record.id} photo" })
    end

    it 'retries a 500 from Azure' do
      azure_answers(500)
      record

      moderate(record)

      expect(ContentModerationService).to have_received(:post).exactly(described_class::ATTEMPTS).times
      expect_one_failure_and_no_verdict
    end

    it "logs and reports Azure's code and message without image data" do
      azure_answers(400)
      record
      logged = []
      allow(Rails.logger).to receive(:warn).and_call_original
      allow(Rails.logger).to receive(:warn).with(/\[moderation\]/) { |line| logged << line }

      moderate(record)

      message = "The image is not valid. #{'y' * 176}"
      expect(logged).to eq(["[moderation] photo not screened: status=400 code=InvalidRequestBody message=#{message}"])
      expect(Sentry).to have_received(:capture_exception)
        .with(an_instance_of(ContentModerationService::PermanentError),
              extra: { unscreened_photo: "Post##{record.id} photo", azure_status: 400,
                       azure_code: 'InvalidRequestBody', azure_message: message }).once
      reported = [logged.join, message]
      expect(reported.join).not_to include('x.png', record.user.email, record.photo.blob.key)
      expect(reported.join).not_to include(Base64.strict_encode64(record.photo.download)[0, 40])
    end

    # QA (S2F-030): independent checks through the real service.
    describe 'QA edge cases' do
      [Net::ReadTimeout, Net::OpenTimeout, Errno::ECONNREFUSED, SocketError].each do |failure|
        it "retries #{failure} reaching Azure, then records one failure with no verdict" do
          allow(ContentModerationService).to receive(:post).and_raise(failure)
          record

          moderate(record)

          expect(ContentModerationService).to have_received(:post).exactly(described_class::ATTEMPTS).times
          expect_one_failure_and_no_verdict
          expect(Sentry).to have_received(:capture_exception)
            .with(an_instance_of(failure), extra: { unscreened_photo: "Post##{record.id} photo" })
        end
      end

      it 'stops at a 400 that follows a 500, with one failure and one Sentry event' do
        answers = [500, 400].map do |status|
          instance_double(HTTParty::Response, success?: false, code: status, body: '')
        end
        allow(ContentModerationService).to receive(:post).and_return(*answers)
        record

        moderate(record)

        expect(ContentModerationService).to have_received(:post).twice
        expect_one_failure_and_no_verdict
        expect(Sentry).to have_received(:capture_exception)
          .with(an_instance_of(ContentModerationService::PermanentError), extra: hash_including(azure_status: 400))
      end

      it 'records an empty upload as one failure without calling Azure' do
        allow(ContentModerationService).to receive(:post)
        photo_post = create(:post)
        photo_post.photo.attach(io: StringIO.new(''), filename: 'x.jpg', content_type: 'image/jpeg')

        moderate(photo_post)

        expect(ContentModerationService).not_to have_received(:post)
        expect(PhotoScreening.find_by(blob_id: photo_post.photo.blob.id))
          .to have_attributes(status: 'failed', attempts: 1)
      end

      it 'leaves an avatar Azure refuses attached, unpurged and unmailed' do
        azure_answers(400)
        user = create(:user)
        user.avatar.attach(io: StringIO.new(TestImages.png), filename: 'a.png', content_type: 'image/png')
        clear_enqueued_jobs

        perform_enqueued_jobs(only: described_class) { described_class.perform_later('User', user.id, 'avatar') }

        expect(ContentModerationService).to have_received(:post).once
        expect(user.reload.avatar).to be_attached
        expect(PhotoScreening.find_by(blob_id: user.avatar.blob.id)).to have_attributes(status: 'failed', attempts: 1)
        expect(enqueued_jobs).to be_empty
        expect(Sentry).not_to have_received(:capture_message)
      end

      it 'does not overwrite an earlier verdict when a later run is refused' do
        azure_answers(400)
        record
        PhotoScreening.record_verdict(record.photo.blob.id, safe: true)

        moderate(record)

        expect(screening.status).to eq('safe')
      end
    end
  end

  # The attachment row exists but the file is not in the storage service (the
  # job outran the upload, or the file was lost). The photo cannot be screened;
  # that is retried in case the file is still on its way, and must never pass
  # silently if it is not.
  describe 'a photo whose file is missing from storage' do
    def remove_stored_file(record, name)
      blob = record.public_send(name).blob
      blob.service.delete(blob.key)
    end

    def moderate_until_given_up(record, name)
      clear_enqueued_jobs
      perform_enqueued_jobs(only: described_class) { described_class.perform_later(record.class.name, record.id, name) }
    end

    let(:service) { instance_double(ContentModerationService, analyze_image: unsafe) }

    before { allow(ContentModerationService).to receive(:new).and_return(service) }

    context 'with a post photo' do
      let(:attachment) { 'photo' }
      let!(:admin) { create(:user, :admin) }
      let(:record) { attach_image(create(:post), :photo) }

      it 'is retried, not discarded unscreened' do
        remove_stored_file(record, :photo)
        clear_enqueued_jobs

        expect { described_class.perform_now('Post', record.id, 'photo') }
          .to have_enqueued_job(described_class).with('Post', record.id, 'photo')
        expect(Sentry).not_to have_received(:capture_exception)
      end

      it 'screens the photo on the retry once the file has arrived' do
        blob = record.photo.blob
        remove_stored_file(record, :photo)
        attempts = 0
        allow(blob.service).to receive(:download).and_wrap_original do |original, *args, &block|
          attempts += 1
          blob.service.upload(blob.key, StringIO.new('img')) if attempts == 2
          original.call(*args, &block)
        end

        moderate_until_given_up(record, 'photo')

        expect(record.reload).to be_under_review
        expect(Sentry).not_to have_received(:capture_exception)
      end

      it 'reports the unscreened photo to Sentry once the retries are used up' do
        remove_stored_file(record, :photo)

        expect { moderate_until_given_up(record, 'photo') }.not_to raise_error

        expect(Sentry).to have_received(:capture_exception)
          .with(instance_of(ActiveStorage::FileNotFoundError),
                extra: { unscreened_photo: "Post##{record.id} photo" }).once
        expect(enqueued_jobs).to be_empty
      end

      it 'treats it like a moderation outage: the post stays up and nobody is notified' do
        remove_stored_file(record, :photo)

        expect { moderate_until_given_up(record, 'photo') }.not_to change(Report, :count)

        expect(record.reload).not_to be_under_review
        expect(record.photo).to be_attached
        expect(service).not_to have_received(:analyze_image)
        expect(ReportNotificationJob).not_to have_been_enqueued
      end
    end

    context 'with an avatar' do
      let(:attachment) { 'avatar' }
      let(:record) { attach_image(create(:user), :avatar) }

      it 'reports to Sentry and leaves the avatar attached, with no email' do
        remove_stored_file(record, :avatar)

        expect { moderate_until_given_up(record, 'avatar') }.not_to have_enqueued_job(ActiveStorage::PurgeJob)

        expect(Sentry).to have_received(:capture_exception)
          .with(instance_of(ActiveStorage::FileNotFoundError),
                extra: { unscreened_photo: "User##{record.id} avatar" }).once
        expect(record.reload.avatar).to be_attached
        expect(AvatarModerationNotificationJob).not_to have_been_enqueued
      end
    end
  end
end
