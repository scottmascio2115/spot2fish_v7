# frozen_string_literal: true

require 'rails_helper'

# The photo of a shared catch, /c/<token>/photo, and its place on the page and
# in the link preview (S2F-161). It answers anyone who holds the link, so it is
# shown only once screened, asks every rule of the page again on each request,
# and gives away neither where the file is stored nor what the camera wrote in it.
RSpec.describe 'Shared catch photo', type: :request do
  include ActiveSupport::Testing::TimeHelpers

  around { |example| freeze_time { example.run } }

  let(:angler) { create(:user, display_name: 'Dan') }
  let(:shared_catch) do
    create(:catch, :public, user: angler, fish: create(:fish, name: 'Walleye'), spot: nil, length: 24.0)
  end
  let(:token) { shared_catch.signed_id(purpose: :catch_share) }
  let(:link) { "/c/#{token}" }
  let(:photo_link) { "#{link}/photo" }
  let(:page_photo) { response.parsed_body.at_css('main img') }

  def preview_images
    response.parsed_body.css('meta[property="og:image"], meta[name="twitter:image"]').pluck('content')
  end

  # The headers of the page (S2F-160), on every answer of the photo.
  def expect_private_headers
    headers = response.headers.to_h.transform_keys(&:downcase)
    expect(headers).to include('x-robots-tag' => 'noindex, noarchive', 'referrer-policy' => 'strict-origin')
    expect(headers['cache-control']).to match(/\bno-store\b/).and(satisfy { |value| value.exclude?('public') })
  end

  def expect_photo
    get photo_link

    expect(response).to have_http_status(:ok)
    expect(TestImages.jpeg?(response.body)).to be(true)
  end

  # Empty, whatever the reason.
  def expect_no_photo(path = photo_link)
    get path

    expect(response).to have_http_status(:not_found)
    expect(response.body).to be_empty
    expect_private_headers
  end

  def expect_page_without_photo
    get link

    expect(response.body).to include('Walleye')
    expect(response.body).not_to include('/photo')
    expect(preview_images).to match([/logo_black/, /logo_black/])
  end

  def lose_rendition(blob)
    stored = blob.variant_records.sole.image.blob
    stored.service.delete(stored.key)
  end

  describe 'a photo that passed screening' do
    it 'serves a screened photo as a JPEG' do
      attach_screened_photo(shared_catch, bytes: TestImages.png(width: 2400, height: 1600), filename: 'big.png')

      expect_photo
      expect(response.media_type).to eq('image/jpeg')
      expect(TestImages.dimensions(response.body)).to eq([1200, 800])
    end

    it 'caps the longer side of an upright photo and never enlarges a small one' do
      attach_screened_photo(shared_catch, bytes: TestImages.png(width: 700, height: 1400), filename: 'tall.png')
      expect_photo
      expect(TestImages.dimensions(response.body)).to eq([600, 1200])

      attach_screened_photo(shared_catch, bytes: TestImages.png(width: 64, height: 48), filename: 'small.png')
      expect_photo
      expect(TestImages.dimensions(response.body)).to eq([64, 48])
    end

    it 'serves one still picture of an animated GIF' do
      attach_screened_photo(shared_catch, bytes: TestImages.gif, filename: 'moving.gif')

      expect_photo
    end

    it 'runs ImageMagick once per photo' do
      attach_screened_photo(shared_catch)
      allow(MiniMagick).to receive(:convert).and_call_original

      2.times { expect_photo }

      expect(MiniMagick).to have_received(:convert).once
    end

    it 'the preview image is the share photo URL' do
      attach_screened_photo(shared_catch)

      get link

      expect(preview_images).to eq(["http://www.example.com#{photo_link}"] * 2)
      expect(page_photo['src']).to eq(photo_link)
      expect(page_photo['alt']).to eq('Walleye caught by Dan')
      expect(response.parsed_body.css('main a[href*="photo"], main .m3-zoomable')).to be_empty
    end

    it 'answers with the photo whatever format is asked for' do
      attach_screened_photo(shared_catch)

      ["#{photo_link}.png", "#{photo_link}.json"].each do |path|
        get path
        expect(response.media_type).to eq('image/jpeg')
      end
      head photo_link
      expect(response).to have_http_status(:ok)
      expect_private_headers
    end

    # The page is what says an angler came from a shared catch; chat apps and
    # pages that embed the photo are not visits.
    it 'does not count as arriving from a shared catch' do
      attach_screened_photo(shared_catch)

      expect_photo

      expect(session[:signup_ref]).to be_nil
    end
  end

  describe 'a photo that did not pass screening' do
    it '404s an unscreened, failed or flagged photo' do
      [nil, 'failed', 'flagged'].each do |verdict|
        attach_screened_photo(shared_catch, verdict: verdict)
        expect_no_photo
      end
    end

    it '404s for a catch with no photo' do
      expect_no_photo
    end

    it 'falls back to the logo' do
      expect_page_without_photo

      [nil, 'failed', 'flagged'].each do |verdict|
        attach_screened_photo(shared_catch, verdict: verdict)
        expect_page_without_photo
      end
    end

    it 'shows it on the next load once the verdict is safe' do
      blob = attach_screened_photo(shared_catch, verdict: 'failed')
      expect_no_photo

      PhotoScreening.record_verdict(blob.id, safe: true)

      expect_photo
      get link
      expect(page_photo['src']).to eq(photo_link)
    end

    it 'hides a replaced photo until it is screened' do
      attach_screened_photo(shared_catch, bytes: TestImages.png(width: 90, height: 60), filename: 'first.png')
      expect_photo

      second = attach_screened_photo(shared_catch, bytes: TestImages.png(width: 50, height: 70),
                                                   filename: 'second.png', verdict: nil)
      expect_no_photo
      expect_page_without_photo

      PhotoScreening.record_verdict(second.id, safe: true)
      expect_photo
      expect(TestImages.dimensions(response.body)).to eq([50, 70])
    end

    # The screening job itself, not a row made by hand: it files a report, which
    # closes the whole link. Allowing the report opens the page, never the photo.
    it 'stays hidden once an admin allows the catch a flagged photo was reported for', :photo_moderation do
      flagged = ContentModerationService::Result.new(flagged: [{ category: 'Violence', severity: 6 }])
      allow(ContentModerationService).to receive(:new)
        .and_return(instance_double(ContentModerationService, analyze_image: flagged))
      admin = create(:user, admin: true)
      attach_screened_photo(shared_catch, verdict: nil)

      ModeratePhotoJob.perform_now('Catch', shared_catch.id, 'photo')
      get link
      expect(response).to have_http_status(:not_found)
      expect_no_photo

      sign_in admin
      post allow_admin_reports_path, params: { reportable_type: 'Catch', reportable_id: shared_catch.id }
      sign_out admin
      expect_page_without_photo
      expect_no_photo
    end

    it '404s once the photo is removed' do
      attach_screened_photo(shared_catch)
      expect_photo

      shared_catch.photo.purge

      expect_no_photo
      expect_page_without_photo
    end

    it '404s a file that is missing from storage, whether or not a rendition was ever made' do
      blob = attach_screened_photo(shared_catch)
      blob.service.delete(blob.key)
      expect_no_photo

      blob = attach_screened_photo(shared_catch)
      expect_photo
      lose_rendition(blob)
      blob.service.delete(blob.key)
      expect { expect_no_photo }.not_to(change { blob.variant_records.pluck(:id) })
    end

    # The header says PNG, the rest is broken. Screening would not call it safe,
    # so in production this is more likely a timeout or a full disk: one log line.
    it '404s a photo ImageMagick cannot read' do
      attach_screened_photo(shared_catch, bytes: file_fixture('corrupt.png').binread, filename: 'corrupt.png')
      expect { CatchShare.new(shared_catch).photo_jpeg }.to raise_error(MiniMagick::Error)
      allow(Rails.logger).to receive(:warn).and_call_original

      expect_no_photo
      expect_no_photo("#{photo_link}.jpg")
      expect(Rails.logger).to have_received(:warn).with('[catch_share] photo not readable: MiniMagick::Error').twice
      expect(Rails.logger).not_to have_received(:warn).with(include(token))
    end

    it '404s a stored file of a type no picture can be made from, and leaves it off the page' do
      # Uploads are refused such a type today, so only an old row can have one.
      attach_screened_photo(shared_catch).update_columns(content_type: 'application/octet-stream')

      expect_no_photo
      expect_page_without_photo
    end
  end

  # Active Storage saves the rendition's row before its file, and from then on
  # trusts the row: a file that never arrived would be a 404 for good.
  describe 'a rendition whose file is missing while the original is still there' do
    let!(:blob) { attach_screened_photo(shared_catch) }

    it 'is made again after the storage failed on the first request' do
      allow(blob.service).to receive(:upload).and_raise(IOError, 'storage is down')
      expect { get photo_link }.to raise_error(IOError)
      broken = blob.variant_records.sole
      allow(blob.service).to receive(:upload).and_call_original

      expect_photo
      # Under the same row and key, so whatever removes the photo removes it.
      expect(blob.variant_records.sole).to eq(broken)

      # Kept: the next request makes nothing.
      allow(MiniMagick).to receive(:convert).and_call_original
      expect_photo
      expect(MiniMagick).not_to have_received(:convert)
    end

    it 'is made once per request, and shown even when storage loses it again' do
      expect_photo
      lose_rendition(blob)
      allow(blob.service).to receive(:upload) # accepted, and lost

      expect_photo

      expect(blob.service).to have_received(:upload).once
    end
  end

  # What storage or the database refuses because the photo changed under the
  # request is one more closed link, not a server error.
  describe 'a photo that changes while the request is being answered' do
    include ActiveJob::TestHelper

    let!(:blob) { attach_screened_photo(shared_catch) }

    # ScrubPhotoLocationJob writes the new file first and its checksum second.
    it '404s between the two steps of a location scrub, and shows the photo once the scrub is done' do
      scrubbed = PhotoLocationScrubber.scrub(blob.download)
      blob.service.upload(blob.key, StringIO.new(scrubbed), checksum: Digest::MD5.base64digest(scrubbed))
      expect_no_photo

      ScrubPhotoLocationJob.perform_now(blob.id)
      expect_photo
    end

    it '404s when the catch and its photo are deleted while the rendition is being made' do
      allow(MiniMagick).to receive(:convert).and_wrap_original do |convert, *args, **options, &block|
        # Another request's queries, so not part of this one's N+1 count.
        Prosopite.pause { perform_enqueued_jobs { shared_catch.destroy! } }
        convert.call(*args, **options, &block)
      end

      expect_no_photo

      expect(MiniMagick).to have_received(:convert).once
      expect(ActiveStorage::Blob.exists?(blob.id)).to be(false)
      expect(ActiveStorage::VariantRecord.where(blob_id: blob.id)).to be_empty
    end
  end

  # Every rule of the page (S2F-160, criterion 2), asked again for the photo.
  # Each starts from a photo that is served, so it is the rule that closes it.
  describe 'when the link does not work' do
    before do
      attach_screened_photo(shared_catch)
      expect_photo
    end

    it 'answers 404 when the catch is private from the start' do
      private_catch = create(:catch, user: angler, spot: nil)
      attach_screened_photo(private_catch)

      expect_no_photo("/c/#{private_catch.signed_id(purpose: :catch_share)}/photo")
    end

    it 'answers 404 when the catch was turned private after sharing, for its own angler too' do
      shared_catch.update!(public: false)
      expect_no_photo

      sign_in angler
      expect_no_photo
    end

    it 'answers 404 when the catch was turned private, to someone who holds a copy of the photo' do
      seen = { 'If-None-Match' => response.headers['ETag'] || '*', 'If-Modified-Since' => 1.day.from_now.httpdate }
      shared_catch.update!(public: false)

      get photo_link, headers: seen
      expect(response).to have_http_status(:not_found)
    end

    it 'answers 404 when the catch has a pending report' do
      create(:report, reportable: shared_catch)
      expect_no_photo
    end

    it 'answers 404 when the catch was deleted' do
      shared_catch.destroy!
      expect_no_photo
    end

    it 'answers 404 when the angler deleted their account' do
      angler.destroy!
      expect_no_photo
    end

    it 'answers 404 when the angler is suspended from posting' do
      create_list(:post, 3, user: angler).each { |post| create(:report, reportable: post) }
      expect(angler).to be_posting_suspended
      expect_no_photo
    end

    it 'answers 404 when the angler is a smoke-test account' do
      angler.update_columns(smoke_test: true)
      expect_no_photo
    end

    it 'answers 404 when the angler is under 18' do
      angler.update!(birthdate: 18.years.ago.to_date + 1)
      expect_no_photo

      angler.update!(birthdate: 18.years.ago.to_date)
      expect_photo
    end

    it 'answers 404 when the viewer blocked the angler or the angler blocked the viewer' do
      blocker = create(:user)
      blocked = create(:user)
      blocker.block(angler)
      angler.block(blocked)

      [blocker, blocked].each do |viewer|
        sign_in viewer
        expect_no_photo
      end
      sign_in create(:user)
      expect_photo
    end

    it 'answers 404 when the flag is off for the angler' do
      allow(FeatureFlag).to receive(:enabled?).and_call_original
      allow(FeatureFlag).to receive(:enabled?).with(:catch_share_link, angler).and_return(false)
      expect_no_photo
    end

    it "follows the flag's stage by the angler's own account, for a signed-out visitor" do
      stage = ''
      allow(ENV).to receive(:fetch).and_call_original
      allow(ENV).to receive(:fetch).with('FEATURE_CATCH_SHARE_LINK', anything) { stage }
      expect_no_photo

      stage = 'admins'
      expect_no_photo
      angler.update_columns(admin: true)
      expect_photo

      stage = 'off'
      expect_no_photo
    end

    it 'answers 404 when the token is malformed, altered or signed for another purpose' do
      ['nope', shared_catch.id.to_s, "#{token}x", token.swapcase, shared_catch.signed_id,
       shared_catch.signed_id(purpose: :other), '%00', '%FF', '%3Cscript%3E'].each do |bad|
        expect_no_photo("/c/#{bad}/photo")
      end
    end
  end

  it 'works again once public or allowed, and for an angler with no birthdate' do
    attach_screened_photo(shared_catch)
    shared_catch.update!(public: false)
    expect_no_photo
    shared_catch.update!(public: true)
    expect_photo

    report = create(:report, reportable: shared_catch)
    expect_no_photo
    report.destroy!
    expect_photo

    angler.update_columns(birthdate: nil)
    expect_photo
  end

  describe 'what it gives away' do
    let(:filename) { 'Honeyhole-dock-46.78.jpg' }

    it 'links to no storage URL' do
      blob = attach_screened_photo(shared_catch, filename: filename)
      expect_photo # makes the rendition, whose own key must stay out too
      hidden = [blob, blob.variant_records.sole.image.blob].flat_map { |file| [file.key, file.signed_id] }
      photo_headers = response.headers.to_h.to_s
      expect(response.location).to be_nil

      get link

      [response.body, response.headers.to_h.to_s, photo_headers].each do |text|
        expect(text).not_to include(*hidden, 'active_storage', 'blob.core.windows.net', 'Honeyhole', '46.78')
      end
    end

    it 'names the file catch.jpg' do
      attach_screened_photo(shared_catch, filename: filename)

      expect_photo

      expect(response.headers['Content-Disposition'])
        .to eq(%(inline; filename="catch.jpg"; filename*=UTF-8''catch.jpg))
    end

    # Run by ImageMagick, as in production (config/environments/test.rb).
    it 'serves no metadata from an original that carries GPS' do
      expect(ActiveStorage.variant_processor).to eq(:mini_magick)
      written = /exif|gps|xap|adobe|TestCam|Fixture|Honeyhole/in
      { 'gps.jpg' => file_fixture('gps.jpg').binread, 'gps.png' => file_fixture('gps.png').binread,
        'xmp.jpg' => jpeg_with(xmp_segment, comment_segment) }.each do |name, original|
        blob = attach_screened_photo(shared_catch, bytes: original, filename: name)
        # The stored file still has it all: only the rendition is clean.
        expect(blob.download).to eq(original)
        expect(original).to match(written), name

        expect_photo

        expect(response.body).not_to match(written), name
        expect(PhotoMetadata.exif(response.body)).to be_nil
        expect(MiniMagick::Image.read(response.body).exif).to be_empty
        expect(blob.variant_records.sole.image.download).to eq(response.body)
      end
    end

    # The camera's orientation tag goes with the rest, so the picture itself is
    # turned upright first. gps.jpg says "turn me a quarter" but is square; this
    # one is not, so a lost turn shows in its size.
    it 'turns a photo upright before dropping the tag that says how' do
      sideways = jpeg_with(exif_segment)
      expect(PhotoMetadata.exif(sideways)).to include(orientation: 6)
      attach_screened_photo(shared_catch, bytes: sideways)

      expect_photo

      expect(TestImages.dimensions(response.body)).to eq([40, 80])
      expect(PhotoMetadata.exif(response.body)).to be_nil
    end

    # An 80 x 40 JPEG with these metadata segments straight after its start.
    def jpeg_with(*segments)
      plain = MiniMagick::Image.read(TestImages.png(width: 80, height: 40)).format('jpg').to_blob
      [plain[0, 2], *segments, plain[2..]].join
    end

    def segment(marker, content)
      "\xFF".b + marker.b + [content.bytesize + 2].pack('n') + content.b
    end

    def xmp_segment
      segment("\xE1", "http://ns.adobe.com/xap/1.0/\x00" \
                      '<x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF exif:GPSLatitude="46,46.8N"/></x:xmpmeta>')
    end

    def comment_segment
      segment("\xFE", 'Honeyhole dock')
    end

    # The EXIF block of gps.jpg: orientation 6 (a quarter turn) and a position.
    def exif_segment
      gps = file_fixture('gps.jpg').binread
      start = gps.index("\xFF\xE1".b)
      gps[start, 2 + gps[start + 2, 2].unpack1('n')]
    end

    it 'keeps the token out of the logged path' do
      attach_screened_photo(shared_catch)
      expect_photo

      expect(StructuredLog.scrub_path(request.path, request.path_parameters)).to eq('/c/[FILTERED]/photo')
    end
  end

  it 'sends noindex and no-store on 200 and 404' do
    attach_screened_photo(shared_catch)
    expect_photo
    expect_private_headers

    expect_no_photo('/c/nope/photo')
  end
end
