# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ModeratePhotoJob, :photo_moderation, type: :job do
  subject(:run) { described_class.new.perform(record.class.name, record.id, attachment) }

  let(:unsafe) { ContentModerationService::Result.new(flagged: [{ category: 'Sexual', severity: 6 }]) }
  let(:safe)   { ContentModerationService::Result.new(flagged: []) }

  before do
    # Attaching a photo in a factory fires the after_commit enqueue; stub it so
    # only the explicit `.new.perform` call under test runs.
    allow(ModeratePhotoJob).to receive(:perform_async)
    allow(ContentModerationService).to receive(:configured?).and_return(true)
    allow(ReportNotificationJob).to receive(:perform_async)
    allow(AvatarModerationNotificationJob).to receive(:perform_async)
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
      expect(ReportNotificationJob).to have_received(:perform_async).with('Post', record.id)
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
      expect(AvatarModerationNotificationJob).to have_received(:perform_async).with(record.id)
    end

    it 'does not email when the avatar is safe' do
      stub_service(safe)
      run
      expect(AvatarModerationNotificationJob).not_to have_received(:perform_async)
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

    it 'swallows a moderation outage and reports it to Sentry' do
      service = instance_double(ContentModerationService)
      allow(service).to receive(:analyze_image).and_raise(ContentModerationService::Error, 'boom')
      allow(ContentModerationService).to receive(:new).and_return(service)

      expect { run }.not_to change(Report, :count)
      expect(Sentry).to have_received(:capture_exception)
    end

    it 'does nothing when the record was deleted' do
      expect { described_class.new.perform('Post', -1, 'photo') }.not_to raise_error
    end
  end

  # The attachment row exists but the file is not in the storage service (the
  # job outran the upload, or the file was lost). The photo cannot be screened;
  # that must never pass silently.
  describe 'a photo whose file is missing from storage' do
    def remove_stored_file(record, name)
      blob = record.public_send(name).blob
      blob.service.delete(blob.key)
    end

    let(:service) { instance_double(ContentModerationService, analyze_image: safe) }

    before { allow(ContentModerationService).to receive(:new).and_return(service) }

    context 'with a post photo' do
      let(:attachment) { 'photo' }
      let!(:admin) { create(:user, :admin) }
      let(:record) { attach_image(create(:post), :photo) }

      before { remove_stored_file(record, :photo) }

      it 'reports the unscreened photo to Sentry instead of raising' do
        expect { run }.not_to raise_error

        expect(Sentry).to have_received(:capture_exception)
          .with(instance_of(ActiveStorage::FileNotFoundError),
                extra: { unscreened_photo: "Post##{record.id} photo" })
      end

      it 'treats it like a moderation outage: the post stays up and nobody is notified' do
        expect { run }.not_to change(Report, :count)

        expect(record.reload).not_to be_under_review
        expect(record.photo).to be_attached
        expect(service).not_to have_received(:analyze_image)
        expect(ReportNotificationJob).not_to have_received(:perform_async)
      end
    end

    context 'with an avatar' do
      let(:attachment) { 'avatar' }
      let(:record) { attach_image(create(:user), :avatar) }

      before { remove_stored_file(record, :avatar) }

      it 'reports to Sentry and leaves the avatar attached, with no email' do
        expect { run }.not_to have_enqueued_job(ActiveStorage::PurgeJob)

        expect(Sentry).to have_received(:capture_exception)
          .with(instance_of(ActiveStorage::FileNotFoundError),
                extra: { unscreened_photo: "User##{record.id} avatar" })
        expect(record.reload.avatar).to be_attached
        expect(AvatarModerationNotificationJob).not_to have_received(:perform_async)
      end
    end
  end
end
