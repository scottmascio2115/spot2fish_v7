# frozen_string_literal: true

require 'rails_helper'

# The whole upload path with the production storage adapter live (against the
# Azurite emulator): an angler uploads through the app's own forms, the page
# links the image, the link redirects to a signed Azure URL that really serves
# the bytes, HEIC photos come back as JPEG variants, moderation reads the file,
# and removing the content removes the blobs. This replaces clicking through
# those steps by hand against a real storage container.
RSpec.describe 'Uploads with the Azure storage service active', :azurite, type: :request do
  include ActiveJob::TestHelper

  before(:context) { @service = AzuriteHelper.start('flow') }

  after(:context) { AzuriteHelper.drop_container(@service) if @service }

  let(:service) { @service }
  let(:user) { create(:user) }
  let(:png) { file_fixture('sample.png').binread }
  let(:heic) { file_fixture('sample.heic').binread }

  around do |example|
    AzuriteHelper.with_app_storage(service) { example.run }
  end

  before { sign_in user }

  def stored_keys
    service.client.list_blobs.to_a
  end

  # The src of the first <img> on the page that points at Active Storage and
  # belongs to `blob` (redirect mode: /rails/active_storage/...).
  def image_src_for(blob)
    sources = response.parsed_body.css('img').pluck('src').compact
    sources.find { |src| src.include?('/rails/active_storage/') && src.include?(blob.signed_id) } ||
      raise("no Active Storage <img> for blob #{blob.id} among #{sources.inspect}")
  end

  # The src of the JPEG variant <img> (a HEIC original is never linked directly).
  def variant_src
    response.parsed_body.css('img').pluck('src').compact
            .find { |candidate| candidate.include?('/rails/active_storage/representations/') }
  end

  # Follows the app's redirect and fetches the signed Azure URL like a browser.
  def fetch_through_app(src)
    get src
    expect(response).to have_http_status(:found)
    expect(response.location).to start_with("#{AzuriteHelper.endpoint}/#{service.container}/")
    AzuriteHelper.http_get(response.location)
  end

  def upload_avatar(fixture, content_type)
    patch my_profile_path, params: { user: { avatar: fixture_file_upload(fixture, content_type) } }
    expect(response).to redirect_to(profile_path(user))
    user.reload.avatar.blob
  end

  def create_post_with_photo(fixture, content_type)
    post posts_path, params: { post: { body: 'Look at this one', photo: fixture_file_upload(fixture, content_type) } }
    user.posts.order(:id).last
  end

  describe 'an avatar' do
    it 'is stored in the container under its blob key, linked on the profile and served by a signed URL' do
      blob = upload_avatar('sample.png', 'image/png')

      expect(blob.service_name).to eq('microsoft')
      expect(service.exist?(blob.key)).to be(true)
      expect(service.client.get_blob_properties(blob.key).content_type).to eq('image/png')

      get profile_path(user)
      served = fetch_through_app(image_src_for(blob))

      expect(served.code).to eq('200')
      expect(served.body.b).to eq(png)
      expect(served['Content-Type']).to eq('image/png')
      expect(served['Content-Disposition']).to start_with('inline; filename="sample.png"')
    end

    it 'removes the old file from the container when it is replaced' do
      old_blob = upload_avatar('sample.png', 'image/png')

      new_blob = perform_enqueued_jobs { upload_avatar('sample.png', 'image/png') }

      expect(new_blob.key).not_to eq(old_blob.key)
      expect(service.exist?(old_blob.key)).to be(false)
      expect(service.exist?(new_blob.key)).to be(true)
    end
  end

  describe 'a post photo' do
    it 'is stored, linked on the post and served by a signed URL' do
      photo_post = create_post_with_photo('sample.png', 'image/png')
      blob = photo_post.photo.blob

      expect(service.download(blob.key)).to eq(png)

      get post_path(photo_post)
      served = fetch_through_app(image_src_for(blob))

      expect([served.code, served['Content-Type']]).to eq(%w[200 image/png])
      expect(served.body.b).to eq(png)
    end

    # Analysed the way production analyses it: both environments set
    # `variant_processor = :mini_magick`, whose analyzer records the size.
    it 'is analysed from storage by the background job (a ranged and a full read)' do
      original = ActiveStorage.variant_processor
      ActiveStorage.variant_processor = :mini_magick
      photo_post = perform_enqueued_jobs { create_post_with_photo('sample.png', 'image/png') }

      expect(photo_post.photo.blob.reload).to be_analyzed
      expect(photo_post.photo.blob.metadata).to include('width' => 16, 'height' => 16)
    ensure
      ActiveStorage.variant_processor = original
    end

    it 'is deleted from the container when the post is deleted' do
      photo_post = create_post_with_photo('sample.png', 'image/png')
      key = photo_post.photo.blob.key
      expect(stored_keys).to include(key)

      perform_enqueued_jobs { delete post_path(photo_post) }

      expect(Post.exists?(photo_post.id)).to be(false)
      expect(stored_keys).not_to include(key)
    end
  end

  # Production transcodes iPhone HEIC photos to JPEG with mini_magick. That
  # needs ImageMagick with HEIC support on the machine: present in the
  # storage-azurite workflow (where its absence fails the run), skipped locally
  # without it.
  describe 'a HEIC photo' do
    def heic_capable_imagemagick?
      %w[magick convert].any? do |tool|
        `#{tool} -list format 2>/dev/null`.match?(/^\s*HEIC\S*\s+\S*\s*r/)
      rescue SystemCallError
        false
      end
    end

    # What production.rb's `variant_processor = :mini_magick` resolves to at boot.
    around do |example|
      original = [ActiveStorage.variant_processor, ActiveStorage.variant_transformer]
      ActiveStorage.variant_processor = :mini_magick
      ActiveStorage.variant_transformer = ActiveStorage::Transformers::ImageMagick
      example.run
    ensure
      ActiveStorage.variant_processor, ActiveStorage.variant_transformer = original
    end

    before do
      next if heic_capable_imagemagick?
      raise 'ImageMagick with HEIC support is required here (AZURITE_REQUIRED is set)' if AzuriteHelper.required?

      # test-off: a developer machine may have an ImageMagick without HEIC |
      # tracking: storage-azurite.yml installs one and sets AZURITE_REQUIRED, which turns this skip into a failure
      skip 'needs ImageMagick with HEIC support' # rubocop:disable RSpec/Pending -- test-off skip tracked above; AZURITE_REQUIRED turns it into a failure in CI
    end

    def expect_jpeg(served)
      expect(served.code).to eq('200')
      expect(served['Content-Type']).to eq('image/jpeg')
      expect(served.body.b).to start_with("\xFF\xD8\xFF".b)
    end

    it 'is served as a JPEG variant that is generated from, and stored back into, the container' do
      photo_post = create_post_with_photo('sample.heic', 'image/heic')
      blob = photo_post.photo.blob
      expect(blob.content_type).to eq('image/heic')
      expect(service.download(blob.key)).to eq(heic)

      get post_path(photo_post)
      src = variant_src
      expect(src).to be_present
      expect_jpeg(fetch_through_app(src))

      variant_blob = blob.variant_records.sole.image.blob
      expect(variant_blob.content_type).to eq('image/jpeg')
      expect(variant_blob.service_name).to eq('microsoft')
      expect(service.exist?(variant_blob.key)).to be(true)

      # A second request reuses the stored variant instead of making another.
      expect { expect_jpeg(fetch_through_app(src)) }.not_to(change(stored_keys, :size))
    end

    it 'has the original and its variant removed from the container when the post is deleted' do
      photo_post = create_post_with_photo('sample.heic', 'image/heic')
      blob = photo_post.photo.blob
      get post_path(photo_post)
      get variant_src
      variant_key = blob.variant_records.sole.image.blob.key
      expect(stored_keys).to include(blob.key, variant_key)

      perform_enqueued_jobs { delete post_path(photo_post) }

      expect(stored_keys).not_to include(blob.key, variant_key)
    end

    it 'is sent to moderation as a JPEG', :photo_moderation do
      bodies = []
      allow(ContentModerationService).to receive(:post) do |_url, options|
        bodies << options[:body]
        instance_double(HTTParty::Response, success?: true, code: 200, body: { categoriesAnalysis: [] }.to_json)
      end
      allow(Sentry).to receive(:capture_exception)

      photo_post = perform_enqueued_jobs(only: ModeratePhotoJob) { create_post_with_photo('sample.heic', 'image/heic') }

      expect(photo_post.photo.blob.content_type).to eq('image/heic')
      expect(bodies.size).to eq(1)
      sent = Base64.strict_decode64(JSON.parse(bodies.first).dig('image', 'content'))
      expect(sent.b).to start_with("\xFF\xD8\xFF".b)
      expect(PhotoScreening.find_by(blob_id: photo_post.photo.blob.id).status).to eq('safe')
      expect(Sentry).not_to have_received(:capture_exception)
    end

    # An iPhone photo, stored by an old release with its position still in it.
    it 'is served on a shared catch page as a JPEG with no metadata, and no trace of the storage' do
      shared_catch = create(:catch, :public, user: user, spot: nil)
      blob = attach_screened_photo(shared_catch, bytes: file_fixture('gps.heic').binread, filename: 'IMG_0001.HEIC')
      expect(PhotoMetadata.exif(service.download(blob.key))[:gps_entries]).to be > 0
      photo_path = catch_share_photo_path(CatchShare.token_for(shared_catch))

      get photo_path

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq('image/jpeg')
      expect(TestImages.jpeg?(response.body)).to be(true)
      expect(response.body).not_to match(/exif|gps/in)
      expect(response.headers.to_h.to_s).not_to include(blob.key, 'IMG_0001', service.container)

      # A lost rendition is made again; a lost original is a 404.
      service.delete(blob.variant_records.sole.image.blob.key)
      get photo_path
      expect(TestImages.jpeg?(response.body)).to be(true)
      service.delete(blob.variant_records.sole.image.blob.key)
      service.delete(blob.key)
      get photo_path
      expect(response).to have_http_status(:not_found)
    end

    it 'still renders for a HEIC file that was already in the container before the adapter changed' do
      key = SecureRandom.base36(28)
      AzuriteHelper::RawRest.put_blob(container: service.container, key:, body: heic, content_type: 'image/heic',
                                      md5: Digest::MD5.base64digest(heic))
      old_blob = ActiveStorage::Blob.create!(key:, filename: 'IMG_0001.HEIC', byte_size: heic.bytesize,
                                             checksum: Digest::MD5.base64digest(heic), content_type: 'image/heic',
                                             service_name: 'microsoft')
      user.avatar.attach(old_blob)

      get profile_path(user)

      expect_jpeg(fetch_through_app(variant_src))
    end
  end

  describe 'photo moderation', :photo_moderation do
    let(:moderation) { instance_double(ContentModerationService) }
    let(:seen) { [] }

    before do
      allow(ContentModerationService).to receive(:new).and_return(moderation)
      allow(moderation).to receive(:analyze_image) do |bytes|
        seen << bytes
        ContentModerationService::Result.new(flagged: [])
      end
      allow(Sentry).to receive(:capture_exception)
    end

    it 'downloads the freshly uploaded photo from the container and screens exactly those bytes' do
      # perform_enqueued_jobs runs the job at the instant the app enqueues it, so
      # a job that starts before the upload has reached storage would fail here.
      perform_enqueued_jobs(only: ModeratePhotoJob) { create_post_with_photo('sample.png', 'image/png') }

      expect(seen).to eq([png])
      expect(Sentry).not_to have_received(:capture_exception)
    end

    it 'retries, then reports, a photo whose file is missing from storage instead of failing silently' do
      photo_post = create_post_with_photo('sample.png', 'image/png')
      service.delete(photo_post.photo.blob.key)
      clear_enqueued_jobs

      perform_enqueued_jobs(only: ModeratePhotoJob) { ModeratePhotoJob.perform_later('Post', photo_post.id, 'photo') }

      expect(seen).to be_empty
      expect(Sentry).to have_received(:capture_exception)
        .with(an_instance_of(ActiveStorage::FileNotFoundError),
              extra: { unscreened_photo: "Post##{photo_post.id} photo" })
    end
  end

  describe 'serving' do
    it 'answers 404 for a blob whose file is gone only at Azure, never a 500 from the app' do
      blob = upload_avatar('sample.png', 'image/png')
      service.delete(blob.key)

      get profile_path(user)
      get image_src_for(blob)

      # Redirect mode: the app signs a URL without contacting storage.
      expect(response).to have_http_status(:found)
      expect(AzuriteHelper.http_get(response.location).code).to eq('404')
    end

    it 'keeps the direct-upload endpoint closed' do
      expect do
        post rails_direct_uploads_path,
             params: { blob: { filename: 'a.png', byte_size: png.bytesize, content_type: 'image/png',
                               checksum: Digest::MD5.base64digest(png) } }, as: :json
      end.not_to change(ActiveStorage::Blob, :count)

      expect(response).to have_http_status(:not_found)
    end
  end
end
