# frozen_string_literal: true

require 'rails_helper'

# HTTP caching on the anonymous pages that print spots. A browser or shared
# cache holding one of these pages must find out, at its next revalidation,
# that a spot left the public listing — whichever way it left — and may hold
# the page unrevalidated for LISTING_MAX_AGE at most. HTTP caching is off in
# the test environment (see BasePublicController), so these examples switch it
# on for themselves.
RSpec.describe 'Public pages HTTP caching', type: :request do
  around do |example|
    original = BasePublicController.http_caching_enabled
    BasePublicController.http_caching_enabled = true
    example.run
  ensure
    BasePublicController.http_caching_enabled = original
  end

  let(:listing_cache_control) { 'max-age=300, public, must-revalidate' }

  # Two listed spots a few miles apart in the same city: the pier stays, the
  # cove is the one that leaves.
  let!(:pier) do
    create(:spot, :public, name: 'Town Pier', state: 'Ohio', city: 'Toledo',
                           lat: 41.6639, long: -83.5552, updated_at: 1.day.ago)
  end
  let!(:cove) do
    create(:spot, :public, name: 'Hidden Cove', state: 'Ohio', city: 'Toledo',
                           lat: 41.7011, long: -83.5203, updated_at: 3.days.ago)
  end
  let!(:cove_owner) { create(:user).tap { |user| cove.users << user } }
  let!(:walleye) { create(:fish, name: 'Walleye') }

  before do
    angler = create(:user)
    create(:catch, :public, user: angler, fish: walleye, spot: pier)
    create(:catch, :public, user: angler, fish: walleye, spot: cove)
  end

  pages = {
    'the directory' => -> { public_spots_path },
    'a state hub' => -> { public_spots_state_path('ohio') },
    'a city hub' => -> { public_spots_city_path('ohio', 'toledo') },
    'map_data' => -> { public_spots_map_data_path },
    "a neighbour's page (nearby list)" => -> { public_spot_path(pier.slug) },
    'a species page' => -> { fish_page_path(walleye.slug) }
  }.freeze

  # Every way a spot leaves Spot.publicly_listed. update_columns on purpose
  # where the app could also write that way: the validator must not depend on
  # updated_at moving.
  delistings = {
    'is made private' => -> { cove.update!(visibility: :private_spot) },
    'is made private without touching updated_at' => lambda {
      cove.update_columns(visibility: Spot.visibilities[:private_spot])
    },
    'is soft-deleted' => -> { cove.update_columns(deleted_at: Time.current) },
    'is destroyed' => -> { cove.destroy! },
    'is reported and hidden' => -> { create(:report, reportable: cove) },
    'has its owner flagged as a smoke account' => -> { cove_owner.update_columns(smoke_test: true) }
  }.freeze

  def conditional_get(path, etag)
    get path, headers: { 'If-None-Match' => etag }
  end

  pages.each do |page, path_for|
    describe page do
      let(:path) { instance_exec(&path_for) }
      let(:cove_slug) { cove.slug }

      before do
        cove_slug
        get path
      end

      it 'is cacheable for five minutes, revalidates, and names both spots' do
        expect(response).to have_http_status(:ok)
        expect(response.headers['Cache-Control']).to eq(listing_cache_control)
        expect(response.headers['ETag']).to be_present
        expect(response.body).to include(pier.slug, cove_slug)
      end

      it 'answers a conditional GET with 304 and no body while nothing changed' do
        etag = response.headers['ETag']

        conditional_get(path, etag)

        expect(response).to have_http_status(:not_modified)
        expect(response.body).to be_empty
        expect(response.headers['ETag']).to eq(etag)
        expect(response.headers['Cache-Control']).to eq(listing_cache_control)
      end

      delistings.each do |how, delist|
        it "answers a conditional GET with a fresh 200 once a spot #{how}" do
          etag = response.headers['ETag']

          instance_exec(&delist)
          conditional_get(path, etag)

          expect(response).to have_http_status(:ok)
          expect(response.headers['ETag']).not_to eq(etag)
          expect(response.body).to include(pier.slug)
          expect(response.body).not_to include(cove_slug)
          expect(response.body).not_to include('Hidden Cove')
        end
      end

      it 'answers a conditional GET with a fresh 200 when a spot joins the listing' do
        etag = response.headers['ETag']

        late = create(:spot, :public, name: 'Late Arrival', state: 'Ohio', city: 'Toledo',
                                      lat: 41.65, long: -83.54, updated_at: 5.days.ago)
        create(:catch, :public, fish: walleye, spot: late)
        conditional_get(path, etag)

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('late-arrival')
      end
    end
  end

  describe "a delisted spot's own page" do
    delistings.each do |how, delist|
      it "is a 404 that no cache may keep once the spot #{how}" do
        path = public_spot_path(cove.slug)
        get path
        etag = response.headers['ETag']
        expect(response).to have_http_status(:ok)

        instance_exec(&delist)
        conditional_get(path, etag)

        expect(response).to have_http_status(:not_found)
        expect(response.headers['Cache-Control']).not_to include('public')
        expect(response.headers['Cache-Control']).not_to include('max-age=300')
        expect(response.body).not_to include('Hidden Cove')
      end
    end
  end

  describe 'the spot page validator' do
    let(:path) { public_spot_path(pier.slug) }

    it 'changes when the species list changes' do
      get path
      etag = response.headers['ETag']
      expect(response.body).to include('Walleye')

      Catch.where(spot: pier).update_all(public: false)
      conditional_get(path, etag)

      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include('Walleye')
    end

    it 'changes when the spot is edited without touching updated_at' do
      get path
      etag = response.headers['ETag']

      pier.update_columns(text: 'Fish the north rail at dusk.')
      conditional_get(path, etag)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Fish the north rail at dusk.')
    end

    it 'sends no Last-Modified, so no cache can guess a longer lifetime from it' do
      get path

      expect(response.headers['Last-Modified']).to be_nil
    end

    # The ETag is public. If exact coordinates fed it, it would move with them
    # and so leak that (and, to a guesser, where) a fuzzed spot's pin moved.
    it 'does not move with exact coordinates inside the same fuzzed cell' do
      cove_path = public_spot_path(cove.slug)
      get cove_path
      spot_etag = response.headers['ETag']
      get public_spots_map_data_path
      map_etag = response.headers['ETag']

      cove.update_columns(lat: 41.7049, long: -83.5249)
      expect(cove.reload.display_lat(nil).to_f).to eq(41.7)

      conditional_get(cove_path, spot_etag)
      expect(response).to have_http_status(:not_modified)
      conditional_get(public_spots_map_data_path, map_etag)
      expect(response).to have_http_status(:not_modified)
    end
  end

  # Without an ORDER BY Postgres returns markers in heap order, which shifts when
  # a row is rewritten: the payload would reshuffle and the ETag change with
  # nothing visible changed.
  describe 'the map_data validator' do
    it 'does not move when listed rows are rewritten in place' do
      spots = Array.new(40) { |i| create(:spot, :public, name: "Filler #{i}", lat: 41.7011, long: -83.5203) }
      get public_spots_map_data_path
      etag = response.headers['ETag']

      spots.first(5).each { |spot| spot.update_columns(lat: 41.7049, strategy: 'x' * 9000) }
      conditional_get(public_spots_map_data_path, etag)

      expect(response).to have_http_status(:not_modified)
    end
  end

  describe 'pages that vary on the visitor' do
    it 'marks a signed-in response private and gives it its own validator' do
      get public_spots_path
      anonymous_etag = response.headers['ETag']

      sign_in create(:user)
      conditional_get(public_spots_path, anonymous_etag)

      expect(response).to have_http_status(:ok)
      expect(response.headers['Cache-Control']).to eq('max-age=300, private, must-revalidate')
      expect(response.body).to include('Open app')
    end

    it 'keeps searches apart from the full directory' do
      get public_spots_path
      etag = response.headers['ETag']

      conditional_get(public_spots_path(q: 'Pier'), etag)

      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include('Hidden Cove')
    end
  end

  describe 'the spot finder landing page' do
    it 'revalidates when the last listed spot in a state leaves' do
      dock = create(:spot, :public, name: 'Lone Dock', state: 'Montana')
      get fishing_spot_finder_path
      etag = response.headers['ETag']
      expect(response.headers['Cache-Control']).to eq(listing_cache_control)
      expect(response.body).to include('Montana Fishing Spots')

      conditional_get(fishing_spot_finder_path, etag)
      expect(response).to have_http_status(:not_modified)

      dock.update!(visibility: :private_spot)
      conditional_get(fishing_spot_finder_path, etag)

      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include('Montana Fishing Spots')
    end
  end

  # S2F-086: the winter section is not spot data, but it is page content the
  # validator must cover: a cache holding the page from before the flag went on,
  # or before the copy was edited, must get the new page at its next revalidation.
  describe 'the species page winter section' do
    let(:path) { fish_page_path(walleye.slug) }

    def winter_notes(text)
      allow(YAML).to receive(:safe_load_file).with(WinterSpeciesNotes::PATH).and_return(
        [{ 'name' => 'Walleye', 'setting' => 'ice', 'text' => text, 'sources' => ['https://www.dnr.state.mn.us/'] }]
      )
      WinterSpeciesNotes.reset!
    end

    before do
      allow(YAML).to receive(:safe_load_file).and_call_original
      winter_notes('Walleye hold on deep breaks under the ice.')
    end

    after { WinterSpeciesNotes.reset! }

    it 'a species page revalidates to a fresh 200 when its winter section appears or changes' do
      stub_const('ENV', ENV.to_h.merge('FEATURE_WINTER_SPECIES_CONTENT' => 'off'))
      get path
      flag_off_etag = response.headers['ETag']
      expect(response.body).not_to include('id="winter"')

      stub_const('ENV', ENV.to_h.merge('FEATURE_WINTER_SPECIES_CONTENT' => 'on'))
      conditional_get(path, flag_off_etag)
      expect(response).to have_http_status(:ok)
      expect(response.body).to include('id="winter"', 'Walleye hold on deep breaks under the ice.')
      flag_on_etag = response.headers['ETag']

      conditional_get(path, flag_on_etag)
      expect(response).to have_http_status(:not_modified)

      winter_notes('Walleye roam the flats at last light late in the season.')
      conditional_get(path, flag_on_etag)
      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Walleye roam the flats at last light late in the season.')
    end

    # QA (S2F-086): at the admins stage the flagged page is one admin's view.
    # It must never be shared-cached, and a guest revalidating with the admin's
    # validator (same browser, after sign-out) must get the guest page.
    it "keeps an admin's flagged page private and gives a guest with its ETag the page without the section" do
      stub_const('ENV', ENV.to_h.merge('FEATURE_WINTER_SPECIES_CONTENT' => 'admins'))
      admin = create(:user, :admin)

      sign_in admin
      get path
      expect(response.body).to include('id="winter"')
      expect(response.headers['Cache-Control']).to include('private')
      expect(response.headers['Cache-Control']).not_to include('public')
      admin_etag = response.headers['ETag']

      sign_out admin
      conditional_get(path, admin_etag)
      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include('id="winter"')
      expect(response.headers['Cache-Control']).to include('public')
      expect(response.headers['ETag']).not_to eq(admin_etag)
    end
  end

  # S2F-087: the best-times page's winter line. While anonymous visitors don't
  # see it (admins or pct:25 stage), a response that shows it is one member's
  # view and must not go into a shared cache; anonymous responses keep 3 hours.
  describe 'the best-times page winter line' do
    let(:best_times_cache_control) { 'max-age=10800, public' }

    before do
      allow(YAML).to receive(:safe_load_file).and_call_original
      allow(YAML).to receive(:safe_load_file).with(WinterSpeciesNotes::PATH).and_return(
        [{ 'name' => 'Walleye', 'setting' => 'ice', 'text' => 'Walleye under the ice.',
           'sources' => ['https://www.dnr.state.mn.us/'] }]
      )
      WinterSpeciesNotes.reset!
    end

    after { WinterSpeciesNotes.reset! }

    it 'best-times page is not shared-cached when it shows the winter line to an admin only' do
      stub_const('ENV', ENV.to_h.merge('FEATURE_WINTER_SPECIES_CONTENT' => 'admins'))

      get best_times_to_fish_path
      expect(response.body).not_to include('Fishing this winter?')
      expect(response.headers['Cache-Control']).to eq(best_times_cache_control)

      sign_in create(:user)
      get best_times_to_fish_path
      expect(response.body).not_to include('Fishing this winter?')
      expect(response.headers['Cache-Control']).to eq(best_times_cache_control)

      sign_in create(:user, :admin)
      get best_times_to_fish_path
      expect(response.body).to include('Fishing this winter?')
      expect(response.headers['Cache-Control']).not_to include('public')
      expect(response.headers['Cache-Control']).not_to include('max-age=10800')
    end

    it 'best-times page keeps its three-hour public cache when anonymous visitors see the winter line' do
      stub_const('ENV', ENV.to_h.merge('FEATURE_WINTER_SPECIES_CONTENT' => 'on'))

      get best_times_to_fish_path
      expect(response.body).to include('Fishing this winter?')
      expect(response.headers['Cache-Control']).to eq(best_times_cache_control)
    end

    it 'best-times page is not shared-cached for a member in the percentage bucket (QA)' do
      stub_const('ENV', ENV.to_h.merge('FEATURE_WINTER_SPECIES_CONTENT' => 'pct:100'))

      get best_times_to_fish_path
      expect(response.body).not_to include('Fishing this winter?')
      expect(response.headers['Cache-Control']).to eq(best_times_cache_control)

      sign_in create(:user)
      get best_times_to_fish_path
      expect(response.body).to include('Fishing this winter?')
      expect(response.headers['Cache-Control']).not_to include('public')
    end

    it 'best-times page keeps its public cache for an admin once every visitor sees the line (QA)' do
      stub_const('ENV', ENV.to_h.merge('FEATURE_WINTER_SPECIES_CONTENT' => 'on'))
      sign_in create(:user, :admin)

      get best_times_to_fish_path
      expect(response.body).to include('Fishing this winter?')
      expect(response.headers['Cache-Control']).to eq(best_times_cache_control)
    end

    it 'best-times page keeps its three-hour public cache when the flag is off' do
      stub_const('ENV', ENV.to_h.merge('FEATURE_WINTER_SPECIES_CONTENT' => 'off'))
      sign_in create(:user, :admin)

      get best_times_to_fish_path
      expect(response.body).not_to include('Fishing this winter?')
      expect(response.headers['Cache-Control']).to eq(best_times_cache_control)
    end
  end

  # S2F-170: a page differs with Do Not Track or Global Privacy Control on (no
  # analytics), so a copy made for one kind of browser is never used for the other.
  describe 'the privacy signals' do
    def vary
      response.headers['Vary'].to_s.split(/,\s*/)
    end

    it 'names the privacy signals in Vary' do
      visitors = [{}, { 'DNT' => '1' }, { 'Sec-GPC' => '1' }]
      { faq_path => 'max-age=21600, public', public_spots_path => listing_cache_control }.each do |path, cache_control|
        visitors.each do |headers|
          get(path, headers:)

          expect(response).to have_http_status(:ok)
          expect(vary).to include('DNT', 'Sec-GPC', 'Accept'), "#{path} with #{headers}: Vary is #{vary}"
          expect(vary).to eq(vary.uniq)
          expect(response.headers['Cache-Control']).to eq(cache_control)
        end
      end
    end

    it 'names them on a 304 as well' do
      get public_spots_path
      conditional_get(public_spots_path, response.headers['ETag'])

      expect(response).to have_http_status(:not_modified)
      expect(vary).to include('DNT', 'Sec-GPC')
    end

    %w[DNT Sec-GPC].each do |header|
      it "gives a browser with the signal its own validator (#{header})" do
        get public_spots_path
        plain_etag = response.headers['ETag']
        get public_spots_path, headers: { header => '1' }
        signal_etag = response.headers['ETag']
        expect(signal_etag).not_to eq(plain_etag)

        get public_spots_path, headers: { header => '1', 'If-None-Match' => plain_etag }
        expect(response).to have_http_status(:ok)
        expect(response.body).to include(pier.slug)

        conditional_get(public_spots_path, signal_etag)
        expect(response).to have_http_status(:ok)
        expect(response.body).to include(pier.slug)
      end

      it "still answers 304 to the same signal (#{header})" do
        get public_spots_path, headers: { header => '1' }
        etag = response.headers['ETag']

        get public_spots_path, headers: { header => '1', 'If-None-Match' => etag }

        expect(response).to have_http_status(:not_modified)
        expect(response.headers['Cache-Control']).to eq(listing_cache_control)
      end
    end
  end

  describe 'pages that list no spots' do
    it 'keep their long public lifetime' do
      get faq_path
      expect(response.headers['Cache-Control']).to eq('max-age=21600, public')

      get fish_index_path
      expect(response.headers['Cache-Control']).to eq('max-age=21600, public')
    end
  end
end
