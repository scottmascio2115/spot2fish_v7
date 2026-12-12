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
