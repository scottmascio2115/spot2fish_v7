# frozen_string_literal: true

require 'rails_helper'

# The follow-up for an upload whose location scrub failed (UploadedImage): it
# removes the GPS position from the stored file, retrying until it can, and
# never deletes the photo.
RSpec.describe ScrubPhotoLocationJob, type: :job do
  include ActiveSupport::Testing::TimeHelpers

  let(:user) { create(:user) }

  def fixture(name)
    Rails.root.join('spec/fixtures/files', name).binread
  end

  # Stores bytes the way a failed upload-time scrub leaves them: unscrubbed.
  def store_unscrubbed(record, attachment, name, type)
    record.public_send(attachment).attach(io: StringIO.new(fixture(name)), filename: name, content_type: type)
    record.save!(validate: false)
    record.public_send(attachment).blob
  end

  around { |example| freeze_time { example.run } }

  # Saving the records enqueues other jobs (photo moderation); only this one counts.
  def queued_rescrubs
    enqueued_jobs.select { |job| job[:job] == described_class }
  end

  it 'removes the GPS from the stored file and keeps its key' do
    blob = store_unscrubbed(create(:post, user: user), :photo, 'gps.jpg', 'image/jpeg')
    expect(PhotoMetadata.exif(blob.download)[:gps_entries]).to be > 0
    before = [blob.key, blob.filename.to_s, blob.content_type]

    described_class.perform_now(blob.id)

    blob.reload
    stored = blob.download
    expect(PhotoMetadata.exif(stored)).to include(gps_entries: 0, orientation: 6)
    expect(blob.checksum).to eq(Digest::MD5.base64digest(stored))
    expect([blob.key, blob.filename.to_s, blob.content_type]).to eq(before)
  end

  it 'scrubs a HEIC avatar too' do
    blob = store_unscrubbed(user, :avatar, 'gps.heic', 'image/heic')

    described_class.perform_now(blob.id)

    expect(PhotoMetadata.exif(blob.reload.download)).to include(gps_entries: 0, orientation: 6)
  end

  it 'does not rewrite a clean photo' do
    blob = store_unscrubbed(create(:catch, user: user), :photo, 'sample.png', 'image/png')
    allow(ActiveStorage::Blob.service).to receive(:upload).and_call_original

    described_class.perform_now(blob.id)

    expect(ActiveStorage::Blob.service).not_to have_received(:upload)
    expect(blob.reload.download).to eq(fixture('sample.png'))
  end

  it 'does not rewrite a photo a second time' do
    blob = store_unscrubbed(create(:post, user: user), :photo, 'gps.jpg', 'image/jpeg')
    described_class.perform_now(blob.id)
    allow(ActiveStorage::Blob.service).to receive(:upload).and_call_original

    described_class.perform_now(blob.id)

    expect(ActiveStorage::Blob.service).not_to have_received(:upload)
  end

  describe 'does nothing for a blob that is gone' do
    before { allow(Sentry).to receive(:capture_exception) }

    it 'when the blob row no longer exists' do
      blob = store_unscrubbed(create(:post, user: user), :photo, 'gps.jpg', 'image/jpeg')
      missing_id = blob.id
      # Blob#delete only removes the stored file; remove the rows themselves.
      ActiveStorage::Attachment.where(blob_id: missing_id).delete_all
      ActiveStorage::Blob.where(id: missing_id).delete_all
      allow(ActiveStorage::Blob).to receive(:find_by).and_call_original

      expect { described_class.perform_now(missing_id) }.not_to raise_error

      expect(ActiveStorage::Blob).to have_received(:find_by).with(id: missing_id)
      expect(queued_rescrubs).to be_empty
      expect(Sentry).not_to have_received(:capture_exception)
    end

    it 'when the file was removed from storage (the photo was replaced)' do
      blob = store_unscrubbed(create(:post, user: user), :photo, 'gps.jpg', 'image/jpeg')
      blob.service.delete(blob.key)

      expect { described_class.perform_now(blob.id) }.not_to raise_error

      expect(queued_rescrubs).to be_empty
      expect(Sentry).not_to have_received(:capture_exception)
      expect(ActiveStorage::Blob.exists?(blob.id)).to be(true)
    end
  end

  it 'discards variants made before the scrub' do
    blob = store_unscrubbed(create(:catch, user: user), :photo, 'gps.heic', 'image/heic')
    variant = blob.variant_records.create!(variation_digest: 'made-before-the-scrub')

    described_class.perform_now(blob.id)

    expect(ActiveStorage::VariantRecord.exists?(variant.id)).to be(false)
  end

  # A run that rewrote the file and then failed part-way through its clean-up
  # is retried. The retry finds the file already clean, but must still finish
  # the clean-up: a checksum that matches the stored bytes and no variants
  # made from the unscrubbed bytes.
  describe 'when the clean-up after the rewrite fails once' do
    let(:post_record) { create(:post, user: user) }
    let!(:blob) { store_unscrubbed(post_record, :photo, 'gps.jpg', 'image/jpeg') }
    let(:failures) { [] }

    before do
      blob.variant_records.create!(variation_digest: 'made-before-the-scrub')
      allow(Sentry).to receive(:capture_exception)
    end

    def fail_once(klass, method)
      allow_any_instance_of(klass).to receive(method).and_wrap_original do |original, *args, **options|
        if failures.empty?
          failures << method
          raise IOError, 'connection dropped'
        end
        original.call(*args, **options)
      end
    end

    def expect_cleaned_up
      stored = blob.reload.download
      expect(PhotoMetadata.exif(stored)).to include(gps_entries: 0, orientation: 6)
      expect(blob.checksum).to eq(Digest::MD5.base64digest(stored))
    end

    after do
      expect(Sentry).not_to have_received(:capture_exception)
      expect(post_record.reload.photo.blob).to eq(blob)
    end

    it 'repairs the checksum and discards the variants on the retry when the checksum write raised' do
      fail_once(ActiveStorage::Blob, :update_columns)

      perform_enqueued_jobs(only: described_class) { described_class.perform_later(blob.id) }

      expect(failures).to eq([:update_columns])
      expect_cleaned_up
      expect(ActiveStorage::VariantRecord.where(blob_id: blob.id)).to be_empty
    end

    it 'discards the variants on the retry when the variant discard raised' do
      fail_once(ActiveStorage::VariantRecord, :destroy)

      perform_enqueued_jobs(only: described_class) { described_class.perform_later(blob.id) }

      expect(failures).to eq([:destroy])
      expect(ActiveStorage::VariantRecord.where(blob_id: blob.id)).to be_empty
      expect_cleaned_up
    end
  end

  it 'leaves a clean photo whose checksum already matches as it is' do
    blob = store_unscrubbed(create(:catch, user: user), :photo, 'sample.png', 'image/png')
    writes = []
    allow_any_instance_of(ActiveStorage::Blob).to receive(:update_columns).and_wrap_original do |original, *args|
      writes << args
      original.call(*args)
    end

    described_class.perform_now(blob.id)

    expect(writes).to be_empty
    expect(blob.reload.checksum).to eq(Digest::MD5.base64digest(fixture('sample.png')))
  end

  # A HEIC photo is shown through a variant. A request that read the
  # unscrubbed bytes just before the rewrite can record its variant just after
  # the job discarded the old ones, so the job queues a second discard of that
  # blob's variants a minute later. It never rewrites the file.
  describe 'the delayed variant discard' do
    let(:blob) { store_unscrubbed(create(:catch, user: user), :photo, 'gps.heic', 'image/heic') }

    def queued_followup
      enqueued_jobs.find { |job| job[:job].name == 'DiscardPhotoVariantsJob' }
    end

    it 'is queued a minute after the scrub, with the blob id' do
      described_class.perform_now(blob.id)

      expect(queued_followup).to include(args: [blob.id])
      expect(queued_followup[:at]).to be_within(1).of(1.minute.from_now.to_f)
    end

    it 'removes a variant recorded after the first discard, without rewriting the file' do
      described_class.perform_now(blob.id)
      late = blob.variant_records.create!(variation_digest: 'recorded-after-the-discard')
      allow(ActiveStorage::Blob.service).to receive(:upload).and_call_original
      expect(queued_followup).not_to be_nil

      ActiveJob::Base.execute(queued_followup.stringify_keys)

      expect(ActiveStorage::VariantRecord.exists?(late.id)).to be(false)
      expect(ActiveStorage::Blob.service).not_to have_received(:upload)
      expect(ActiveStorage::Blob.exists?(blob.id)).to be(true)
    end

    it 'is not queued when the blob is gone' do
      missing_id = blob.id
      ActiveStorage::Attachment.where(blob_id: missing_id).delete_all
      ActiveStorage::Blob.where(id: missing_id).delete_all

      described_class.perform_now(missing_id)

      expect(queued_followup).to be_nil
    end
  end

  describe 'when every run fails' do
    let(:post_record) { create(:post, user: user) }
    let!(:blob) { store_unscrubbed(post_record, :photo, 'gps.jpg', 'image/jpeg') }
    let(:attempts) { [] }

    before do
      allow(Sentry).to receive(:capture_exception)
      allow(Rails.logger).to receive(:error).and_call_original
      allow(StoredPhotoLocationScrub).to receive(:scrub_blob) do |scrubbed|
        attempts << scrubbed.id
        raise IOError, "disk said no at #{scrubbed.filename}"
      end
    end

    it 'retries, then reports the blob id once and leaves the photo' do
      perform_enqueued_jobs { described_class.perform_later(blob.id) }

      expect(attempts).to eq([blob.id] * 5)
      expect(queued_rescrubs).to be_empty
      expect(Sentry).to have_received(:capture_exception).once
      expect(Sentry).to have_received(:capture_exception)
        .with(an_instance_of(IOError), extra: { unscrubbed_photo_blob_id: blob.id })
      expect(Rails.logger).to have_received(:error)
        .with("[uploads] Location re-scrub gave up: blob=#{blob.id} IOError")
      expect(Rails.logger).not_to have_received(:error).with(/disk said no/)
      expect(ActiveStorage::Blob.exists?(blob.id)).to be(true)
      expect(post_record.reload.photo).to be_attached
      expect(post_record.photo.blob).to eq(blob)
    end

    it 'waits longer before each retry' do
      described_class.perform_later(blob.id)
      waits = []

      4.times do
        job = queued_rescrubs.sole
        enqueued_jobs.delete(job)
        ActiveJob::Base.execute(job.stringify_keys)
        waits << (queued_rescrubs.sole.fetch(:at) - Time.current.to_f)
      end

      expect(waits).to all(be > 0)
      expect(waits).to eq(waits.sort)
      expect(waits.uniq.size).to eq(4)
      expect(Sentry).not_to have_received(:capture_exception)
    end
  end

  it 'is put back on the queue if its worker process dies' do
    expect(described_class.recover_after_process_death).to be(true)
  end

  it 'runs on the default queue' do
    expect(described_class.new(1).queue_name).to eq('default')
  end
end
