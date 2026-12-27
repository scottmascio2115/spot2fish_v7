# frozen_string_literal: true

require 'rails_helper'

# The second, delayed variant discard ScrubPhotoLocationJob queues after it
# re-scrubs a photo: a variant recorded from the unscrubbed bytes while the
# scrub ran is removed. The photo itself is never touched.
RSpec.describe DiscardPhotoVariantsJob, type: :job do
  include ActiveSupport::Testing::TimeHelpers

  let(:user) { create(:user) }

  around { |example| freeze_time { example.run } }

  def store(record, name, type)
    record.photo.attach(io: Rails.root.join('spec/fixtures/files', name).open, filename: name, content_type: type)
    record.save!(validate: false)
    record.photo.blob
  end

  it "discards that blob's variant records and no other blob's" do
    blob = store(create(:catch, user: user), 'gps.heic', 'image/heic')
    other = store(create(:post, user: user), 'gps.heic', 'image/heic')
    stale = blob.variant_records.create!(variation_digest: 'recorded-during-the-scrub')
    kept = other.variant_records.create!(variation_digest: 'someone-elses')

    described_class.perform_now(blob.id)

    expect(ActiveStorage::VariantRecord.exists?(stale.id)).to be(false)
    expect(ActiveStorage::VariantRecord.exists?(kept.id)).to be(true)
  end

  it 'neither reads nor rewrites the photo, and keeps it and its record' do
    record = create(:catch, user: user)
    blob = store(record, 'gps.heic', 'image/heic')
    blob.variant_records.create!(variation_digest: 'recorded-during-the-scrub')
    before = [blob.key, blob.checksum, blob.download]
    allow(ActiveStorage::Blob.service).to receive(:upload).and_call_original
    allow(ActiveStorage::Blob.service).to receive(:download).and_call_original

    described_class.perform_now(blob.id)

    expect(ActiveStorage::Blob.service).not_to have_received(:upload)
    expect(ActiveStorage::Blob.service).not_to have_received(:download)
    blob.reload
    expect([blob.key, blob.checksum, blob.download]).to eq(before)
    expect(record.reload.photo.blob).to eq(blob)
  end

  it 'does nothing for a blob that is gone' do
    allow(Sentry).to receive(:capture_exception)

    expect { described_class.perform_now(0) }.not_to raise_error

    expect(enqueued_jobs.select { |job| job[:job] == described_class }).to be_empty
    expect(Sentry).not_to have_received(:capture_exception)
  end

  it 'retries a failure, then reports it once and drops the job' do
    attempts = 0
    allow(Sentry).to receive(:capture_exception)
    allow(StoredPhotoLocationScrub).to receive(:discard_variants) do
      attempts += 1
      raise ActiveRecord::ConnectionTimeoutError
    end

    allow(Rails.logger).to receive(:error).and_call_original

    perform_enqueued_jobs { described_class.perform_later(42) }

    expect(attempts).to eq(3)
    expect(Rails.logger).to have_received(:error)
      .with(/\A\[uploads\] Variant re-discard gave up: blob=42 job=\S+ ActiveRecord::ConnectionTimeoutError\z/)
    expect(Sentry).to have_received(:capture_exception)
      .with(an_instance_of(ActiveRecord::ConnectionTimeoutError),
            extra: hash_including(dropped_job: described_class.name, executions: 3)).once
  end

  it 'is put back on the queue if its worker process dies' do
    expect(described_class.recover_after_process_death).to be(true)
  end

  it 'runs on the default queue' do
    expect(described_class.new(1).queue_name).to eq('default')
  end
end
