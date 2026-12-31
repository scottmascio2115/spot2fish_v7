# frozen_string_literal: true

require 'rails_helper'

RSpec.describe CatchShare do
  include ActiveSupport::Testing::TimeHelpers
  include QueryCounter

  around { |example| freeze_time { example.run } }

  let(:angler) { create(:user, display_name: 'Dan', email: 'danforth@example.com') }
  let(:walleye) { create(:fish, name: 'Walleye') }
  let(:spot) { create(:spot, :public, users: [angler], city: 'Duluth', state: 'Minnesota') }
  let(:shared_catch) do
    create(:catch, :public, user: angler, fish: walleye, spot: spot, length: 24.0, weight: 5.25,
                            caught_at: Time.zone.local(2026, 6, 3, 5, 47))
  end
  let(:share) { described_class.new(shared_catch) }

  def open_to?(viewer = nil)
    described_class.new(Catch.find(shared_catch.id)).open_to?(viewer)
  end

  def report_posts(count)
    create_list(:post, count, user: angler).each { |post| create(:report, reportable: post) }
  end

  describe '.find! and .token_for' do
    let(:token) { described_class.token_for(shared_catch) }

    it 'finds the catch its token was made for' do
      expect(described_class.find!(token, viewer: nil).record).to eq(shared_catch)
    end

    it 'gives a catch the same token every time, with no expiry' do
      first = token
      travel 5.years
      expect(described_class.token_for(shared_catch)).to eq(first)
      expect(described_class.find!(first, viewer: nil).record).to eq(shared_catch)
    end

    it 'raises for a token that is missing, malformed, altered, for another purpose or for another model' do
      bad = [nil, '', 'nope', shared_catch.id.to_s, "#{token}x", token.chop, shared_catch.signed_id,
             shared_catch.signed_id(purpose: :other), angler.signed_id(purpose: :catch_share)]

      bad.each do |value|
        expect { described_class.find!(value, viewer: nil) }.to raise_error(ActiveRecord::RecordNotFound), value.inspect
      end
    end

    it 'raises when the catch is gone or not open to the viewer' do
      token
      shared_catch.update!(public: false)
      expect { described_class.find!(token, viewer: angler) }.to raise_error(ActiveRecord::RecordNotFound)

      shared_catch.destroy!
      expect { described_class.find!(token, viewer: nil) }.to raise_error(ActiveRecord::RecordNotFound)
    end
  end

  # Decides whether a post may fetch and keep a preview of an address (S2F-167).
  describe '.link?' do
    let(:token) { described_class.token_for(shared_catch) }

    it 'link? knows a share link by its signed token, on any host, with a trailing slash, suffix or query' do
      encoded = token.sub('--', '%2D%2d')
      all_encoded = token.each_byte.map { |byte| format('%%%02X', byte) }.join
      hosts = %w[https://spot2fish.com https://WWW.example.com http://127.0.0.1:3000]
      ["/c/#{token}", "/c/#{token}/", "/c/#{token}.html", "/c/#{token}.json/", "/c/#{token}?utm_source=x#top",
       "//c/#{token}", "/c//#{token}", "///c///#{token}//", "/c/#{encoded}", "/c/#{all_encoded}",
       "/c//#{encoded}.html?x=1",
       # The catch's photo (S2F-161) sits under the same token.
       "/c/#{token}/photo", "/c/#{token}/photo/", "/c/#{token}/photo.jpg", "/c/#{token}/photo?v=1#top",
       "//c//#{token}//photo//", "/c/#{encoded}/photo", "/c/#{all_encoded}/photo"].each do |path|
        hosts.each do |host|
          expect(described_class.link?("#{host}#{path}")).to be(true), "#{host}#{path}"
        end
      end
    end

    it 'link? is false for any other address' do
      others = ['/c/', '/c', '/c/some-channel', "/c/#{token.chop}", "/c/#{token}x", "/c/#{shared_catch.signed_id}",
                "/c/#{angler.signed_id(purpose: :catch_share)}", "/x/c/#{token}", "/c/#{token}/more",
                "/c/#{token}/photos", "/c/#{token}/photo/more", "/c/#{token}/more/photo", '/c/some-channel/photo',
                "/C/#{token}",
                "/catches/#{token}", "/?next=/c/#{token}", '/c/%FF%FE', '/c/%', ''].map { |path| "https://example.com#{path}" }

      [*others, nil, '', "https://exa mple.com/c/#{token}", 'mailto:dan@example.com', 'mailto:x'].each do |url|
        expect(described_class.link?(url)).to be(false), url.inspect
      end
    end

    it 'still counts a catch that is private or deleted, without a query' do
      url = "https://spot2fish.com/c/#{token}"
      shared_catch.update!(public: false)
      expect(described_class.link?(url)).to be(true)

      shared_catch.destroy!
      queries = []
      ActiveSupport::Notifications.subscribed(->(event) { queries << event.payload[:sql] }, 'sql.active_record') do
        expect(described_class.link?(url)).to be(true)
      end
      expect(queries).to be_empty
    end
  end

  describe '#open_to?' do
    it 'is open only when every rule holds' do
      expect(open_to?).to be(true)

      closing = {
        'private' => -> { shared_catch.update!(public: false) },
        'reported' => -> { create(:report, reportable: shared_catch) },
        'by a smoke-test account' => -> { angler.update_columns(smoke_test: true) },
        'by a suspended angler' => -> { report_posts(3) },
        'flagged off' => -> { allow(FeatureFlag).to receive(:enabled?).and_return(false) }
      }
      closing.each do |reason, close|
        ActiveRecord::Base.transaction(requires_new: true) do
          close.call
          expect(open_to?).to be(false), "open although the catch is #{reason}"
          raise ActiveRecord::Rollback
        end
      end
    end

    it 'stays open for an angler with fewer reported items than a suspension takes' do
      report_posts(2)

      expect(open_to?).to be(true)
    end

    it 'asks the flag about the angler, never the viewer' do
      viewer = create(:user, :admin)
      allow(FeatureFlag).to receive(:enabled?) { |name, user| name == :catch_share_link && user == angler }
      expect(open_to?).to be(true)
      expect(open_to?(viewer)).to be(true)

      allow(FeatureFlag).to receive(:enabled?) { |_name, user| user == viewer }
      expect(open_to?(viewer)).to be(false)
    end

    it 'is closed to either side of a block' do
      blocked = create(:user)
      blocker = create(:user)
      angler.block(blocked)
      blocker.block(angler)

      expect(open_to?(blocked)).to be(false)
      expect(open_to?(blocker)).to be(false)
      expect(open_to?(create(:user))).to be(true)
      expect(open_to?(angler)).to be(true)
      expect(open_to?).to be(true)
    end

    it 'is closed for an angler under 18 and opens on their 18th birthday' do
      angler.update!(birthdate: 17.years.ago.to_date)
      birthday = angler.birthdate.advance(years: 18)

      expect(open_to?).to be(false)
      travel_to birthday.prev_day.in_time_zone.end_of_day
      expect(open_to?).to be(false)
      travel_to birthday.in_time_zone
      expect(open_to?).to be(true)
    end

    it 'is open for an angler with no birthdate' do
      angler.update_columns(birthdate: nil)

      expect(open_to?).to be(true)
    end
  end

  describe '.shareable_ids' do
    def shareable_ids(catches = [Catch.find(shared_catch.id)], user: User.find(angler.id))
      described_class.shareable_ids(user, catches)
    end

    def opens?
      described_class.find!(described_class.token_for(shared_catch), viewer: nil).present?
    rescue ActiveRecord::RecordNotFound
      false
    end

    it 'shareable_ids agrees with find! for every closed case' do
      cases = {
        'open' => [true, -> {}],
        'by an angler with no birthdate' => [true, -> { angler.update_columns(birthdate: nil) }],
        'by an angler with two reported posts' => [true, -> { report_posts(2) }],
        'reported, then allowed' => [true, -> { create(:report, reportable: shared_catch, status: :dismissed) }],
        'private' => [false, -> { shared_catch.update!(public: false) }],
        'reported' => [false, -> { create(:report, reportable: shared_catch) }],
        'by a smoke-test account' => [false, -> { angler.update_columns(smoke_test: true) }],
        'by a suspended angler' => [false, -> { report_posts(3) }],
        'by an angler under 18' => [false, -> { angler.update_columns(birthdate: 17.years.ago.to_date) }],
        'flagged off' => [false, -> { allow(FeatureFlag).to receive(:enabled?).and_return(false) }]
      }
      shared_catch
      cases.each do |reason, (open, change)|
        ActiveRecord::Base.transaction(requires_new: true) do
          change.call
          expect(opens?).to be(open), "find! when the catch is #{reason}"
          expect(shareable_ids).to eq(Set.new(open ? [shared_catch.id] : [])), "shareable_ids when it is #{reason}"
          raise ActiveRecord::Rollback
        end
        shared_catch.reload
        angler.reload
      end
    end

    it 'leaves out a deleted catch' do
      stale = Catch.find(shared_catch.id)
      shared_catch.destroy!

      expect(opens?).to be(false)
      expect(shareable_ids([stale])).to be_empty
    end

    it "never lists another angler's catch, and asks the flag about the angler" do
      other = create(:user)
      theirs = create(:catch, :public, user: other, fish: walleye)
      allow(FeatureFlag).to receive(:enabled?) { |name, user| name == :catch_share_link && user == angler }

      expect(shareable_ids([shared_catch, theirs])).to eq(Set[shared_catch.id])
      expect(shareable_ids([shared_catch, theirs], user: other)).to be_empty
    end

    it 'asks nothing for no public catch, and the same number of queries for one catch as for many' do
      one = [shared_catch]
      hidden = [create(:catch, user: angler, fish: walleye)]
      expect(count_queries { expect(shareable_ids([], user: angler)).to be_empty }).to eq(0)
      expect(count_queries { expect(shareable_ids(hidden, user: angler)).to be_empty }).to eq(0)

      many = one + create_list(:catch, 4, :public, user: angler, fish: walleye, spot: spot)
      few = count_queries { expect(shareable_ids(one, user: angler).size).to eq(1) }
      expect(count_queries { expect(shareable_ids(many, user: angler).size).to eq(5) }).to eq(few)
    end
  end

  describe '.photo_pending_ids' do
    it 'lists a catch while its current photo has no safe verdict, never one without a photo' do
      pending_ids = -> { described_class.photo_pending_ids([Catch.find(shared_catch.id)]) }
      expect(pending_ids.call).to be_empty

      blob = attach_screened_photo(shared_catch, verdict: nil)
      expect(pending_ids.call).to eq(Set[shared_catch.id])
      PhotoScreening.record_failure(blob.id)
      expect(pending_ids.call).to eq(Set[shared_catch.id])
      PhotoScreening.record_verdict(blob.id, safe: true)
      expect(pending_ids.call).to be_empty

      attach_screened_photo(shared_catch, verdict: nil)
      expect(pending_ids.call).to eq(Set[shared_catch.id])
    end

    it 'answers for many catches in one query over loaded photos' do
      safe = create(:catch, :public, user: angler, fish: walleye, spot: spot)
      attach_screened_photo(safe)
      attach_screened_photo(shared_catch, verdict: nil)
      loaded = Catch.where(id: [safe.id, shared_catch.id]).with_attached_photo.to_a

      expect(count_queries { expect(described_class.photo_pending_ids(loaded)).to eq(Set[shared_catch.id]) }).to eq(1)
      expect(count_queries { described_class.photo_pending_ids([]) }).to eq(0)
    end
  end

  describe '#angler_name' do
    it 'names the angler by display name only' do
      expect(share.angler_name).to eq('Dan')

      [nil, '', '   '].each do |blank|
        angler.update_columns(display_name: blank)
        expect(described_class.new(shared_catch.reload).angler_name).to eq('A Spot2fish angler')
      end
    end
  end

  describe '#place' do
    it 'is the city and state of a listed spot' do
      expect(share.place).to eq('Duluth, Minnesota')
    end

    it 'place never falls back to address or free-text location' do
      spot.update_columns(city: nil, state: '', location: 'FREE-TEXT-LOCATION', address: '12 Secret Lane')

      expect(share.place).to eq('a secret spot')
    end

    it 'is a secret spot for every spot that is not publicly listed, and for none' do
      hidden = {
        private: create(:spot, users: [angler], city: 'Duluth', state: 'Minnesota'),
        shared: create(:spot, :shared, users: [angler], city: 'Duluth', state: 'Minnesota'),
        reported: create(:spot, :public, users: [angler], city: 'Duluth').tap { |s| create(:report, reportable: s) },
        deleted: create(:spot, :public, users: [angler], city: 'Duluth', deleted_at: Time.current),
        smoke: create(:spot, :public, users: [create(:user, :smoke_test)], city: 'Duluth'),
        missing: nil
      }
      hidden.each do |kind, hidden_spot|
        shared_catch.update!(spot: hidden_spot)
        expect(described_class.new(shared_catch).place).to eq('a secret spot'), kind.to_s
      end
    end
  end

  describe '#photo' do
    def photo
      described_class.new(Catch.find(shared_catch.id)).photo
    end

    it 'photo is present only with a safe verdict for the current file' do
      expect(photo).to be_nil

      first = attach_screened_photo(shared_catch, verdict: nil)
      expect(photo).to be_nil
      %w[failed flagged].each do |status|
        PhotoScreening.find_or_initialize_by(blob: first).update!(status: status)
        expect(photo).to be_nil, status
      end
      PhotoScreening.record_verdict(first.id, safe: true)
      expect(photo.blob).to eq(first)

      # A verdict is about one file, not about the catch.
      second = attach_screened_photo(shared_catch, verdict: nil)
      expect(photo).to be_nil
      PhotoScreening.record_verdict(second.id, safe: true)
      expect(photo.blob).to eq(second)
    end

    it 'is there for every type a member may upload, and for no file a JPEG cannot be made from' do
      blob = attach_screened_photo(shared_catch)
      UploadedImage::ALLOWED_CONTENT_TYPES.each do |type|
        blob.update_columns(content_type: type)
        expect(photo).to be_present, type
      end

      blob.update_columns(content_type: 'application/octet-stream')
      expect(photo).to be_nil
    end

    it 'is not shown unscreened where moderation is switched off' do
      expect(ContentModerationService).not_to be_enabled
      attach_screened_photo(shared_catch, verdict: nil)

      expect(photo).to be_nil
    end
  end

  # Active Storage saves a rendition's row first and uploads its file after. These
  # step in between the two, where another request or a deletion can fall: no
  # file may be left in storage that no row knows, for nothing would remove it.
  describe '#photo_jpeg while a rendition is being uploaded' do
    include ActiveJob::TestHelper

    let!(:original) { attach_screened_photo(shared_catch) }
    let(:service) { original.service }
    let(:uploaded) { [] }

    def photo_jpeg
      described_class.new(Catch.find(shared_catch.id)).photo_jpeg
    end

    # Runs the block when the next upload is about to start, then lets it go on.
    def before_next_upload(&step)
      allow(service).to receive(:upload).and_wrap_original do |upload, key, *args, **options|
        uploaded << key
        pending_step = step
        step = nil
        pending_step&.call
        upload.call(key, *args, **options)
      end
    end

    def files_left
      uploaded.uniq.select { |key| service.exist?(key) }
    end

    def delete_catch
      perform_enqueued_jobs { shared_catch.reload.destroy! }
    end

    it 'gives a second request the photo too, and leaves one file that goes with the catch' do
      second = nil
      before_next_upload { perform_enqueued_jobs { second = photo_jpeg } }

      first = photo_jpeg

      expect(TestImages.jpeg?(first)).to be(true)
      expect(second).to eq(first)
      expect(files_left).to eq([original.variant_records.sole.image.blob.key])

      delete_catch
      expect(files_left).to be_empty
    end

    it 'leaves no file when the catch is deleted during the first upload' do
      before_next_upload { delete_catch }

      expect(photo_jpeg).to be_nil

      expect(uploaded).to be_present
      expect(files_left).to be_empty
    end

    it 'leaves no file when the catch is deleted while a lost rendition is made again' do
      photo_jpeg
      service.delete(original.variant_records.sole.image.blob.key)
      before_next_upload { delete_catch }

      expect(photo_jpeg).to be_nil

      expect(uploaded).to be_present
      expect(files_left).to be_empty
    end

    it 'shows nothing for a rendition whose file record was just removed' do
      photo_jpeg
      original.variant_records.sole.image.purge

      expect(photo_jpeg).to be_nil
    end

    it 'keeps the size and checksum of the row true to a file that was made again' do
      photo_jpeg
      stored = original.variant_records.sole.image.blob
      service.delete(stored.key)
      stored.update_columns(checksum: 'of another ImageMagick', byte_size: 1)

      jpeg = photo_jpeg

      expect(stored.reload.byte_size).to eq(jpeg.bytesize)
      expect(stored.open(&:read)).to eq(jpeg) # verifies the checksum
    end
  end

  describe 'the words on the page and in its preview' do
    it 'titles the catch by length, else by weight, else by species' do
      expect(share.title).to eq('24 in walleye, caught by Dan')

      shared_catch.length = nil
      expect(share.title).to eq('5.25 lb walleye, caught by Dan')

      shared_catch.weight = nil
      expect(share.title).to eq('Walleye, caught by Dan')
    end

    it 'titles the catch of an angler with no display name' do
      angler.update_columns(display_name: nil)

      expect(described_class.new(shared_catch.reload).title).to eq('24 in walleye, caught by a Spot2fish angler')
    end

    # What the angler's own share sheet says (S2F-162).
    it 'titles the share sheet by size and species, never by spot or angler' do
      expect(share.share_title).to eq('24 in walleye on Spot2fish')

      shared_catch.length = nil
      expect(share.share_title).to eq('5.25 lb walleye on Spot2fish')

      shared_catch.weight = nil
      expect(share.share_title).to eq('Walleye on Spot2fish')
    end

    it 'gives length and weight with their units, nil when not logged' do
      expect(share).to have_attributes(length: '24 in', weight: '5.25 lb')

      shared_catch.assign_attributes(length: nil, weight: nil)
      expect(share).to have_attributes(length: nil, weight: nil)
    end

    it "gives the day in the catch's own zone" do
      shared_catch.assign_attributes(caught_at: Time.utc(2026, 6, 1, 0, 30), caught_at_zone: 'America/New_York')

      expect(share.caught_on).to eq('May 31, 2026')
      expect(share.description).to end_with('on May 31, 2026.')
    end

    it 'gives the day of the catch, never the time' do
      expect(share.caught_on).to eq('Jun 3, 2026')
    end

    it 'describes where and when' do
      expect(share.description).to eq('Caught in Duluth, Minnesota on Jun 3, 2026.')

      shared_catch.update!(spot: nil)
      expect(described_class.new(shared_catch).description).to eq('Caught at a secret spot on Jun 3, 2026.')
    end
  end
end
