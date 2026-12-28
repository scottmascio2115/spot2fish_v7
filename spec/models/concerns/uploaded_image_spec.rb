# frozen_string_literal: true

require 'rails_helper'

# When the upload-time location scrub fails, the upload still goes ahead
# (fail-open) and the stored photo is queued for a re-scrub once Active Storage
# has written it.
RSpec.describe UploadedImage do
  let(:user) { create(:user) }

  def upload(name = 'gps.jpg', type = 'image/jpeg')
    Rack::Test::UploadedFile.new(Rails.root.join('spec/fixtures/files', name), type)
  end

  def fail_scrub
    allow(PhotoLocationScrubber).to receive(:scrub_file!).and_raise(IOError, 'tempfile went away')
  end

  before { allow(Sentry).to receive(:capture_exception) }

  describe '.scrub_location' do
    it 'returns :failed when the scrub raises, after reporting it' do
      fail_scrub

      expect(described_class.scrub_location(upload)).to eq(:failed)
      expect(Sentry).to have_received(:capture_exception).with(an_instance_of(IOError))
    end

    it 'returns what the scrubber returns when it works' do
      expect(described_class.scrub_location(upload)).to eq(:scrubbed)
      expect(described_class.scrub_location(upload('sample.png', 'image/png'))).to eq(:unchanged)
    end

    it 'returns nil for something that is not a form upload' do
      expect(described_class.scrub_location({ io: StringIO.new('x'), filename: 'x.png' })).to be_nil
    end

    # A form upload can be closed and still be stored: Active Storage reopens it.
    it 'removes the location from an upload whose file has already been closed' do
      tempfile = Tempfile.new(['gps', '.jpg'], binmode: true)
      tempfile.write(file_fixture('gps.jpg').binread)
      tempfile.close
      photo = ActionDispatch::Http::UploadedFile.new(tempfile: tempfile, filename: 'gps.jpg', type: 'image/jpeg')

      post = create(:post, user: user, body: 'hi', photo: photo)

      expect(PhotoMetadata.exif(post.photo.download)[:gps_entries]).to eq(0)
    end

    it 'logs the kind of failure, never its message, which can name the file' do
      fail_scrub
      allow(Rails.logger).to receive(:error)

      described_class.scrub_location(upload)

      expect(Rails.logger).to have_received(:error).with('[uploads] Location scrub failed: IOError').once
    end
  end

  describe '.problems_with' do
    def photo_of(byte_size)
      ActiveStorage::Blob.new(filename: 'catch.jpg', content_type: 'image/jpeg', byte_size: byte_size)
    end

    it 'accepts a photo of exactly 25 MB' do
      expect(described_class.problems_with(photo_of(25.megabytes))).to be_empty
    end

    it 'refuses a photo one byte over, and tells the angler the limit in MB' do
      expect(described_class.problems_with(photo_of(25.megabytes + 1)))
        .to eq(['is too large (the limit is 25 MB)'])
    end
  end

  describe 'the re-scrub after a failed upload scrub' do
    # One entry per perform_later: the blob id, and whether its file was in
    # the storage service at that moment.
    let(:enqueued) { [] }

    before do
      allow(ScrubPhotoLocationJob).to receive(:perform_later) do |blob_id|
        blob = ActiveStorage::Blob.find_by(id: blob_id)
        enqueued << { blob_id: blob_id, stored: blob.present? && blob.service.exist?(blob.key) }
      end
    end

    it 'is queued after the file has been stored' do
      fail_scrub
      post = build(:post, user: user, body: 'hi')
      post.photo = upload
      post.save!

      expect(enqueued).to eq([{ blob_id: post.photo.blob.id, stored: true }])
    end

    it 'is queued for an avatar replaced on a persisted user' do
      fail_scrub
      user.avatar = upload
      user.save!

      expect(enqueued).to eq([{ blob_id: user.avatar.blob.id, stored: true }])
    end

    it 'is queued once when the record is saved twice in one transaction' do
      fail_scrub
      post = build(:post, user: user, body: 'hi')
      post.photo = upload

      ActiveRecord::Base.transaction do
        post.save!
        post.update!(body: 'edited')
      end

      expect(enqueued.size).to eq(1)
    end

    it 'is not queued when the transaction rolls back, and is queued by the save that commits' do
      fail_scrub
      post = build(:post, user: user, body: 'hi')
      post.photo = upload

      ActiveRecord::Base.transaction do
        post.save!
        raise ActiveRecord::Rollback
      end
      expect(enqueued).to be_empty

      post = build(:post, user: user, body: 'hi')
      post.photo = upload
      post.save!
      expect(enqueued.size).to eq(1)
    end

    # An attachment and its blob have separate ids, which are often equal in a
    # test database. The spare blob moves them apart, so for at least one of
    # the two photos they differ.
    it 'is queued for the photo itself, not for another file that shares its attachment id' do
      fail_scrub
      first = create(:post, user: user, body: 'one', photo: upload)
      ActiveStorage::Blob.create_and_upload!(io: StringIO.new('spare'), filename: 'spare.txt')
      second = create(:post, user: user, body: 'two', photo: upload)

      expect(enqueued.pluck(:blob_id)).to eq([first.photo.blob.id, second.photo.blob.id])
    end

    it 'is not queued for a photo whose save was undone inside a transaction that still commits' do
      fail_scrub
      post = build(:post, user: user, body: 'hi')

      ActiveRecord::Base.transaction do
        post.save!
        ActiveRecord::Base.transaction(requires_new: true) do
          post.update!(photo: upload)
          raise ActiveRecord::Rollback
        end
      end

      expect(Post.find(post.id).photo).not_to be_attached
      expect(enqueued).to be_empty
    end

    it 'is not queued when a later assignment to the same attachment scrubs cleanly' do
      post = build(:post, user: user, body: 'hi')
      fail_scrub
      post.photo = upload
      allow(PhotoLocationScrubber).to receive(:scrub_file!).and_call_original
      post.photo = upload
      post.save!

      expect(enqueued).to be_empty
    end

    it 'is not queued again by a later save that does not change the photo' do
      fail_scrub
      post = build(:post, user: user, body: 'hi')
      post.photo = upload
      post.save!
      enqueued.clear

      post.update!(body: 'edited')

      expect(enqueued).to be_empty
    end

    it 'is not queued for a photo attached without the setter' do
      post = build(:post, user: user, body: 'hi')
      post.photo.attach(io: StringIO.new('img'), filename: 'x.png', content_type: 'image/png')
      post.save!

      expect(enqueued).to be_empty
    end
  end

  describe 'accepts_image' do
    def rescrub_callbacks(klass)
      klass._save_callbacks.count { |callback| callback.filter == :schedule_location_rescrub }
    end

    it 'registers the re-scrub callback once per class that accepts images' do
      expect([Post, Catch, User].map { |klass| rescrub_callbacks(klass) }).to eq([1, 1, 1])
      expect(rescrub_callbacks(Spot)).to eq(0)
    end

    it 'registers it once even when a class accepts two images' do
      stub_const('TwoPhotoPost', Class.new(ApplicationRecord) do
        self.table_name = 'posts'
        has_one_attached :photo
        has_one_attached :cover
        accepts_image :photo
        accepts_image :cover
      end)

      expect(rescrub_callbacks(TwoPhotoPost)).to eq(1)
    end

    it 'does not register it again in a subclass that accepts the image again' do
      stub_const('RepostedPost', Class.new(Post) { accepts_image :photo })

      expect(rescrub_callbacks(RepostedPost)).to eq(1)
    end
  end
end
