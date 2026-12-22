# frozen_string_literal: true

require 'rails_helper'
require 'rake'

# The backfill for photos stored before uploads were scrubbed on the way in.
RSpec.describe StoredPhotoLocationScrub do
  def fixture(name)
    Rails.root.join('spec/fixtures/files', name).binread
  end

  # Attaches bytes the way an old release stored them: no scrubbing.
  def store_unscrubbed(record, attachment, name, type)
    record.public_send(attachment).attach(io: StringIO.new(fixture(name)), filename: name, content_type: type)
    record.save!(validate: false)
    record.public_send(attachment).blob
  end

  let(:user) { create(:user) }

  it 'removes the position from stored post photos, catch photos and avatars' do
    blobs = [
      store_unscrubbed(create(:post, user: user), :photo, 'gps.jpg', 'image/jpeg'),
      store_unscrubbed(create(:catch, user: user), :photo, 'gps.heic', 'image/heic'),
      store_unscrubbed(user, :avatar, 'gps.jpg', 'image/jpeg')
    ]
    blobs.each { |blob| expect(PhotoMetadata.exif(blob.download)[:gps_entries]).to be > 0 }

    result = described_class.call

    expect(result.to_a).to eq([3, 3, 0])
    blobs.each do |blob|
      stored = blob.reload.download
      expect(PhotoMetadata.exif(stored)).to include(gps_entries: 0, orientation: 6)
      expect(blob.checksum).to eq(Digest::MD5.base64digest(stored))
      expect(blob.byte_size).to eq(stored.bytesize)
    end
  end

  it 'keeps the storage key, so links to the photo keep working' do
    blob = store_unscrubbed(create(:post, user: user), :photo, 'gps.jpg', 'image/jpeg')

    expect { described_class.call }.not_to(change { [blob.reload.key, blob.filename.to_s, blob.content_type] })
    expect { blob.open(&:read) }.not_to raise_error # the checksum is verified on open
  end

  it 'discards variants made from the unscrubbed file' do
    blob = store_unscrubbed(create(:post, user: user), :photo, 'gps.heic', 'image/heic')
    variant = blob.variant_records.create!(variation_digest: 'made-before-the-scrub')

    described_class.call

    expect(ActiveStorage::VariantRecord.exists?(variant.id)).to be(false)
  end

  it 'rewrites nothing on a second run, or for a photo that never had a position' do
    store_unscrubbed(create(:post, user: user), :photo, 'gps.jpg', 'image/jpeg')
    clean = store_unscrubbed(create(:catch, user: user), :photo, 'sample.png', 'image/png')
    described_class.call
    allow(ActiveStorage::Blob.service).to receive(:upload).and_call_original

    result = described_class.call

    expect(result.to_a).to eq([2, 0, 0])
    expect(ActiveStorage::Blob.service).not_to have_received(:upload)
    expect(clean.reload.download).to eq(fixture('sample.png'))
    expect(MiniMagick::Image.read(clean.download).dimensions).to eq([16, 16])
  end

  it 'reports a photo it cannot process and carries on with the rest' do
    missing = store_unscrubbed(create(:post, user: user), :photo, 'gps.jpg', 'image/jpeg')
    fine = store_unscrubbed(create(:catch, user: user), :photo, 'gps.jpg', 'image/jpeg')
    missing.service.delete(missing.key)
    allow(Sentry).to receive(:capture_exception)
    lines = []

    result = described_class.call { |line| lines << line }

    expect(result.to_a).to eq([2, 1, 1])
    expect(PhotoMetadata.exif(fine.reload.download)[:gps_entries]).to eq(0)
    expect(lines).to include("FAILED blob #{missing.id}: ActiveStorage::FileNotFoundError")
    expect(Sentry).to have_received(:capture_exception).once
  end

  describe '.scrub_blob' do
    it 'scrub_blob rewrites one blob' do
      blob = store_unscrubbed(create(:post, user: user), :photo, 'gps.jpg', 'image/jpeg')
      other = store_unscrubbed(create(:catch, user: user), :photo, 'gps.jpg', 'image/jpeg')
      key = blob.key

      expect(described_class.scrub_blob(blob)).to eq(:scrubbed)

      stored = blob.reload.download
      expect(PhotoMetadata.exif(stored)).to include(gps_entries: 0, orientation: 6)
      expect(blob.checksum).to eq(Digest::MD5.base64digest(stored))
      expect(blob.key).to eq(key)
      expect(PhotoMetadata.exif(other.reload.download)[:gps_entries]).to be > 0
    end

    it 'returns :unchanged for a clean blob and raises when the file is missing' do
      clean = store_unscrubbed(create(:catch, user: user), :photo, 'sample.png', 'image/png')
      missing = store_unscrubbed(create(:post, user: user), :photo, 'gps.jpg', 'image/jpeg')
      missing.service.delete(missing.key)

      expect(described_class.scrub_blob(clean)).to eq(:unchanged)
      expect { described_class.scrub_blob(missing) }.to raise_error(ActiveStorage::FileNotFoundError)
    end

    it 'with repair: true, fixes a stale checksum and discards the variants of a photo that is already clean' do
      blob = store_unscrubbed(create(:post, user: user), :photo, 'gps.jpg', 'image/jpeg')
      described_class.scrub_blob(blob)
      blob.update_columns(checksum: Digest::MD5.base64digest(fixture('gps.jpg')))
      variant = blob.variant_records.create!(variation_digest: 'made-before-the-scrub')

      expect(described_class.scrub_blob(blob, repair: true)).to eq(:unchanged)

      expect(blob.reload.checksum).to eq(Digest::MD5.base64digest(blob.download))
      expect(ActiveStorage::VariantRecord.exists?(variant.id)).to be(false)
    end

    it 'without repair (the rake path), leaves a clean photo and its variants alone' do
      blob = store_unscrubbed(create(:catch, user: user), :photo, 'sample.png', 'image/png')
      variant = blob.variant_records.create!(variation_digest: 'already-clean')

      expect { described_class.scrub_blob(blob) }.not_to(change { blob.reload.checksum })

      expect(ActiveStorage::VariantRecord.exists?(variant.id)).to be(true)
    end
  end

  it 'leaves attachments that are not member photos alone' do
    blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new(fixture('gps.jpg')), filename: 'other.jpg')

    expect(described_class.call.checked).to eq(0)
    expect(PhotoMetadata.exif(blob.download)[:gps_entries]).to be > 0
  end

  describe 'rake photos:scrub_locations' do
    before(:all) { Rails.application.load_tasks if Rake::Task.tasks.empty? }

    let(:task) { Rake::Task['photos:scrub_locations'] }

    before { task.reenable }

    it 'scrubs and prints a summary' do
      blob = store_unscrubbed(create(:post, user: user), :photo, 'gps.jpg', 'image/jpeg')

      expect { task.invoke }.to output(/Checked 1 photo\(s\): 1 scrubbed, 0 failed\./).to_stdout

      expect(PhotoMetadata.exif(blob.reload.download)[:gps_entries]).to eq(0)
    end

    it 'exits non-zero when a photo could not be processed' do
      blob = store_unscrubbed(create(:post, user: user), :photo, 'gps.jpg', 'image/jpeg')
      blob.service.delete(blob.key)
      allow(Sentry).to receive(:capture_exception)

      expect { task.invoke }.to raise_error(SystemExit).and output(/1 failed/).to_stdout.and output.to_stderr
    end
  end
end
