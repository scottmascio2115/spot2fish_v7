# frozen_string_literal: true

require 'rails_helper'

# What a member may upload as a post photo, a catch photo or an avatar, and
# what is taken out of it before it is stored: these files are served to
# other anglers exactly as stored.
RSpec.describe 'Photo uploads', type: :request do
  RSpec::Matchers.define_negated_matcher :not_change, :change

  let(:user) { create(:user) }
  let(:fish) { create(:fish) }

  before { sign_in user }

  def upload(name, type)
    fixture_file_upload(name, type)
  end

  # A file with the given bytes, name and declared type.
  def forged_upload(content, filename, declared_type)
    file = Tempfile.new([File.basename(filename, '.*'), File.extname(filename)], binmode: true)
    file.write(content)
    file.rewind
    Rack::Test::UploadedFile.new(file.path, declared_type, original_filename: filename)
  end

  def create_post(photo)
    post posts_path, params: { post: { body: 'Look at this', photo: photo } }
  end

  def create_catch(photo)
    post catches_path, params: { catch: { fish_id: fish.id, caught_at: Time.current, public: '1', photo: photo } }
  end

  def update_avatar(photo)
    patch my_profile_path, params: { user: { display_name: 'Angler', avatar: photo } }
  end

  describe 'where the photo was taken' do
    {
      'a JPEG' => ['gps.jpg', 'image/jpeg'],
      'a HEIC' => ['gps.heic', 'image/heic']
    }.each do |label, (name, type)|
      it "is removed from #{label} post photo before it is stored" do
        create_post(upload(name, type))

        stored = user.posts.last.photo.download
        expect(PhotoMetadata.exif(stored)).to include(gps_entries: 0, orientation: 6)
        expect(stored.bytesize).to eq(file_fixture(name).size)
      end

      it "is removed from #{label} catch photo before it is stored" do
        create_catch(upload(name, type))

        expect(PhotoMetadata.exif(user.catches.last.photo.download)[:gps_entries]).to eq(0)
      end

      it "is removed from #{label} avatar before it is stored" do
        update_avatar(upload(name, type))

        expect(PhotoMetadata.exif(user.reload.avatar.download)[:gps_entries]).to eq(0)
      end
    end

    it 'leaves the stored checksum matching the stored bytes' do
      create_post(upload('gps.jpg', 'image/jpeg'))

      blob = user.posts.last.photo.blob
      expect(blob.checksum).to eq(Digest::MD5.base64digest(blob.download))
      expect(blob.checksum).not_to eq(Digest::MD5.base64digest(file_fixture('gps.jpg').binread))
    end

    it 'still stores the photo if scrubbing fails, and reports it' do
      allow(PhotoLocationScrubber).to receive(:scrub_file!).and_raise(ArgumentError, 'boom')
      allow(Sentry).to receive(:capture_exception)

      expect { create_post(upload('gps.jpg', 'image/jpeg')) }.to change(Post, :count).by(1)

      expect(user.posts.last.photo).to be_attached
      expect(Sentry).to have_received(:capture_exception).with(an_instance_of(ArgumentError))
    end
  end

  # The upload-time scrub fails open (above); the stored photo is then
  # re-scrubbed in the background by ScrubPhotoLocationJob.
  describe 'when the upload-time scrub fails' do
    let(:scrub_failing) { true }

    before do
      allow(PhotoLocationScrubber).to receive(:scrub_file!).and_raise(IOError, 'tempfile went away') if scrub_failing
      allow(Sentry).to receive(:capture_exception)
    end

    {
      'post photo' => [->(spec, file) { spec.create_post(file) }, ->(u) { u.posts.last.photo }],
      'catch photo' => [->(spec, file) { spec.create_catch(file) }, ->(u) { u.catches.last.photo }],
      'avatar' => [->(spec, file) { spec.update_avatar(file) }, ->(u) { u.reload.avatar }]
    }.each do |label, (send_upload, stored)|
      it "queues a re-scrub of the stored photo when the upload-time scrub fails (#{label})" do
        send_upload.call(self, upload('gps.jpg', 'image/jpeg'))

        attachment = stored.call(user)
        expect(attachment).to be_attached
        expect(Sentry).to have_received(:capture_exception).with(an_instance_of(IOError)).once
        expect(ScrubPhotoLocationJob).to have_been_enqueued.exactly(:once).with(attachment.blob.id)
      end

      context 'when the scrub succeeds' do
        let(:scrub_failing) { false }

        it "queues no re-scrub when the scrub succeeds (#{label})" do
          send_upload.call(self, upload('gps.jpg', 'image/jpeg'))

          expect(stored.call(user)).to be_attached
          expect(ScrubPhotoLocationJob).not_to have_been_enqueued
        end
      end
    end

    it 'removes the location in the background when the upload-time scrub fails' do
      create_post(upload('gps.jpg', 'image/jpeg'))
      create_catch(upload('gps.heic', 'image/heic'))
      blobs = [user.posts.last.photo.blob, user.catches.last.photo.blob]
      before = blobs.map { |blob| [blob.key, blob.filename.to_s, blob.content_type] }
      blobs.each { |blob| expect(PhotoMetadata.exif(blob.download)[:gps_entries]).to be > 0 }

      perform_enqueued_jobs

      blobs.each(&:reload)
      blobs.each do |blob|
        stored = blob.download
        expect(PhotoMetadata.exif(stored)).to include(gps_entries: 0, orientation: 6)
        expect(blob.checksum).to eq(Digest::MD5.base64digest(stored))
      end
      expect(blobs.map { |blob| [blob.key, blob.filename.to_s, blob.content_type] }).to eq(before)
    end

    # QA (S2F-145): the edit path assigns through the same setter, and the
    # photo it replaces may be purged before its own re-scrub runs.
    it 're-scrubs a replacement photo on edit, and the replaced photo leaves nothing to report' do
      create_catch(upload('gps.jpg', 'image/jpeg'))
      catch_record = user.catches.last
      old_blob_id = catch_record.photo.blob.id

      patch catch_path(catch_record), params: { catch: { photo: upload('gps.heic', 'image/heic') } }

      new_blob = catch_record.reload.photo.blob
      expect(new_blob.id).not_to eq(old_blob_id)
      expect(ScrubPhotoLocationJob).to have_been_enqueued.with(new_blob.id)

      perform_enqueued_jobs

      expect(PhotoMetadata.exif(new_blob.reload.download)).to include(gps_entries: 0, orientation: 6)
      expect(Sentry).not_to have_received(:capture_exception).with(anything, hash_including(:extra))
    end

    # QA (S2F-145): a resized variant built while the stored file still had
    # its GPS is a copy of the location; after the re-scrub the variant that is
    # served must be rebuilt from the clean file. Variants are made the way
    # production makes them (mini_magick, production.rb).
    it 'serves a resized variant without GPS once the re-scrub has run' do
      original = [ActiveStorage.variant_processor, ActiveStorage.variant_transformer]
      ActiveStorage.variant_processor = :mini_magick
      ActiveStorage.variant_transformer = ActiveStorage::Transformers::ImageMagick
      create_post(upload('gps.jpg', 'image/jpeg'))
      photo = user.posts.last.photo
      leaked = photo.variant(resize_to_limit: [8, 8]).processed
      expect(PhotoMetadata.exif(leaked.download)[:gps_entries]).to be > 0

      perform_enqueued_jobs

      photo = Post.find(user.posts.last.id).photo
      expect(photo.blob.variant_records).to be_empty
      rebuilt = photo.variant(resize_to_limit: [8, 8]).processed
      expect(PhotoMetadata.exif(rebuilt.download)[:gps_entries]).to eq(0)
    ensure
      ActiveStorage.variant_processor, ActiveStorage.variant_transformer = original
    end

    # QA (S2F-145 round 2): real variants, through the upload path, for the
    # two privacy-audit fixes. Variant processing opens the blob with checksum
    # verification, so a stale checksum would also stop the photo being shown.
    describe 'with real variants' do
      around do |example|
        original = [ActiveStorage.variant_processor, ActiveStorage.variant_transformer]
        ActiveStorage.variant_processor = :mini_magick
        ActiveStorage.variant_transformer = ActiveStorage::Transformers::ImageMagick
        example.run
      ensure
        ActiveStorage.variant_processor, ActiveStorage.variant_transformer = original
      end

      def resized(photo)
        photo.variant(resize_to_limit: [8, 8]).processed
      end

      it 'finishes the clean-up on the retry when the checksum write fails once' do
        create_post(upload('gps.jpg', 'image/jpeg'))
        photo = user.posts.last.photo
        expect(PhotoMetadata.exif(resized(photo).download)[:gps_entries]).to be > 0
        failed = []
        allow_any_instance_of(ActiveStorage::Blob).to receive(:update_columns).and_wrap_original do |original, attrs|
          if attrs.key?(:checksum) && failed.empty?
            failed << attrs
            raise IOError, 'connection dropped'
          end
          original.call(attrs)
        end

        perform_enqueued_jobs(only: ScrubPhotoLocationJob)

        # The first run rewrote the file and then failed: stale checksum, leaked variant still recorded.
        expect(failed.size).to eq(1)
        blob = ActiveStorage::Blob.find(photo.blob.id)
        expect(blob.checksum).not_to eq(Digest::MD5.base64digest(blob.download))
        expect(blob.variant_records).not_to be_empty
        expect(ScrubPhotoLocationJob).to have_been_enqueued.with(blob.id)

        perform_enqueued_jobs(only: ScrubPhotoLocationJob) # the retry

        expect(failed.size).to eq(1)
        photo = Post.find(user.posts.last.id).photo
        stored = photo.blob.download
        expect(PhotoMetadata.exif(stored)).to include(gps_entries: 0, orientation: 6)
        expect(photo.blob.checksum).to eq(Digest::MD5.base64digest(stored))
        expect(photo.blob.variant_records).to be_empty
        expect(PhotoMetadata.exif(resized(photo).download)[:gps_entries]).to eq(0)
        expect(Sentry).not_to have_received(:capture_exception).with(anything, hash_including(:extra))
      end

      it 'removes a variant recorded from the unscrubbed bytes after the re-scrub, once the delayed discard runs' do
        create_post(upload('gps.jpg', 'image/jpeg'))
        photo = user.posts.last.photo
        leaked = resized(photo)
        leaked_bytes = leaked.download
        digest = leaked.variation.digest

        perform_enqueued_jobs(only: ScrubPhotoLocationJob)
        # A request that read the old bytes records its variant after the job's own discard.
        late = photo.blob.reload.variant_records.create!(variation_digest: digest)
        late.image.attach(io: StringIO.new(leaked_bytes), filename: 'late.jpg', content_type: 'image/jpeg')
        late_image = late.image.blob
        photo = Post.find(user.posts.last.id).photo
        expect(PhotoMetadata.exif(resized(photo).download)[:gps_entries]).to be > 0

        perform_enqueued_jobs(only: DiscardPhotoVariantsJob)
        perform_enqueued_jobs(only: ActiveStorage::PurgeJob)

        photo = Post.find(user.posts.last.id).photo
        expect(ActiveStorage::VariantRecord.exists?(late.id)).to be(false)
        expect(ActiveStorage::Blob.exists?(late_image.id)).to be(false)
        expect(PhotoMetadata.exif(photo.blob.download)).to include(gps_entries: 0, orientation: 6)
        expect(PhotoMetadata.exif(resized(photo).download)[:gps_entries]).to eq(0)
      end
    end

    it 'queues no re-scrub for a refused file' do
      create_post(forged_upload('<svg xmlns="http://www.w3.org/2000/svg"/>', 'catch.svg', 'image/svg+xml'))
      expect(flash[:alert]).to include('Photo must be a JPEG')

      stub_const('UploadedImage::MAX_BYTES', 50)
      create_catch(upload('gps.jpg', 'image/jpeg'))
      expect(response).to have_http_status(:unprocessable_content)

      expect(ScrubPhotoLocationJob).not_to have_been_enqueued
    end

    it 'queues no re-scrub when the save fails validation' do
      expect do
        post catches_path, params: { catch: { fish_id: fish.id, caught_at: Time.current, weight: '-1',
                                              photo: upload('gps.jpg', 'image/jpeg') } }
      end.not_to change(Catch, :count)

      expect(response).to have_http_status(:unprocessable_content)
      expect(ScrubPhotoLocationJob).not_to have_been_enqueued
    end
  end

  describe 'files that are not photos' do
    forgeries = {
      'an HTML page named .png and declared image/png' =>
        ['<html><body><script>alert(1)</script></body></html>', 'catch.png', 'image/png'],
      'an SVG' => ['<svg xmlns="http://www.w3.org/2000/svg"><script>alert(1)</script></svg>', 'catch.svg',
                   'image/svg+xml'],
      'an SVG named .jpg and declared image/jpeg' =>
        ['<?xml version="1.0"?><svg xmlns="http://www.w3.org/2000/svg"></svg>', 'catch.jpg', 'image/jpeg'],
      'a PDF' => ["%PDF-1.4\n1 0 obj\n<<>>\nendobj\n", 'catch.pdf', 'application/pdf'],
      'a text file' => ['just some words', 'notes.txt', 'text/plain'],
      'a file with no declared type' => ['just some words', 'notes', 'application/octet-stream']
    }

    forgeries.each do |label, (content, filename, declared_type)|
      it "refuses #{label} as a post photo and stores nothing" do
        expect { create_post(forged_upload(content, filename, declared_type)) }
          .to not_change(Post, :count).and not_change(ActiveStorage::Blob, :count)

        expect(flash[:alert]).to include('Photo must be a JPEG, PNG, GIF, WebP or HEIC image')
      end

      it "refuses #{label} as a catch photo and shows the form again" do
        expect { create_catch(forged_upload(content, filename, declared_type)) }
          .to not_change(Catch, :count).and not_change(ActiveStorage::Blob, :count)

        expect(response).to have_http_status(:unprocessable_content)
        expect(response.body).to include('must be a JPEG, PNG, GIF, WebP or HEIC image')
      end

      it "refuses #{label} as an avatar and shows the form again" do
        update_avatar(forged_upload(content, filename, declared_type))

        expect(response).to have_http_status(:unprocessable_content)
        expect(response.body).to include('must be a JPEG, PNG, GIF, WebP or HEIC image')
        expect(user.reload.avatar).not_to be_attached
        expect(user.display_name).not_to eq('Angler')
      end
    end

    it 'keeps the avatar the angler already had when a bad file is refused' do
      update_avatar(upload('sample.png', 'image/png'))
      original = user.reload.avatar.blob

      update_avatar(forged_upload('<svg xmlns="http://www.w3.org/2000/svg"/>', 'me.svg', 'image/svg+xml'))

      expect(response).to have_http_status(:unprocessable_content)
      expect(user.reload.avatar.blob).to eq(original)
    end
  end

  describe 'size' do
    it 'refuses a photo over 25 MB' do
      stub_const('UploadedImage::MAX_BYTES', 50)

      expect { create_post(upload('sample.png', 'image/png')) }.not_to change(Post, :count)

      expect(flash[:alert]).to include('Photo is too large')
    end

    it 'sets the limit at 25 MB' do
      expect(UploadedImage::MAX_BYTES).to eq(25.megabytes)
    end
  end

  describe 'photos it accepts' do
    { 'sample.png' => 'image/png', 'sample.heic' => 'image/heic', 'gps.jpg' => 'image/jpeg' }.each do |name, type|
      it "stores #{name}" do
        expect { create_post(upload(name, type)) }.to change(Post, :count).by(1)

        expect(user.posts.last.photo.blob.content_type).to eq(type)
      end
    end

    it 'lets a record whose stored photo predates the rules be edited without re-uploading' do
      legacy = create(:post, user: user, body: 'old')
      legacy.photo.attach(io: StringIO.new('<svg xmlns="http://www.w3.org/2000/svg"/>'), filename: 'old.svg',
                          content_type: 'image/svg+xml')
      legacy.save!(validate: false)

      expect(legacy.reload.update(body: 'edited')).to be(true)
    end

    it 'still attaches the preset avatars' do
      DefaultAvatars.attach(user, DefaultAvatars.keys.first)

      expect(user.reload.avatar).to be_attached
    end
  end
end
