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
