# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'PublicSpots', type: :request do
  describe 'GET /fishing-spots (directory)' do
    it 'renders publicly for a guest and lists public spots' do
      public_spot = create(:spot, :public, name: 'Santa Monica Pier')
      create(:spot, name: 'Private Hole') # private, must not appear

      get public_spots_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Santa Monica Pier')
      expect(response.body).not_to include('Private Hole')
      expect(public_spot.slug).to be_present
    end

    it 'filters by the q search param' do
      create(:spot, :public, name: 'Huntington Beach Pier')
      create(:spot, :public, name: 'Malibu Lagoon')

      get public_spots_path, params: { q: 'Huntington' }

      expect(response.body).to include('Huntington Beach Pier')
      expect(response.body).not_to include('Malibu Lagoon')
    end

    it 'orders state groups alphabetically with stateless spots last' do
      create(:spot, :public, name: 'Zebra Cove', state: 'Ohio')
      create(:spot, :public, name: 'Aardvark Point', state: 'Texas')
      create(:spot, :public, name: 'Mystery Bank', state: nil)

      get public_spots_path

      ohio = response.body.index('id="state-ohio"')
      texas = response.body.index('id="state-texas"')
      other = response.body.index('id="state-other"')
      expect(ohio).to be < texas
      expect(texas).to be < other
    end

    it 'renders a letter nav linking each letter to its first state' do
      create(:spot, :public, name: 'Buckeye Lake', state: 'Ohio')
      create(:spot, :public, name: 'Snake River Bend', state: 'Oregon')
      create(:spot, :public, name: 'Gulf Pier', state: 'Alabama')
      create(:spot, :public, name: 'Roadside Pond', state: nil)

      get public_spots_path

      expect(response.body).to include('aria-label="Jump to state"')
      expect(response.body).to include('<a href="#state-alabama">A</a>')
      expect(response.body).to include('<a href="#state-ohio">O</a>') # Ohio before Oregon
      expect(response.body).not_to include('href="#state-oregon"')
      expect(response.body).to include('<a href="#state-other">Other</a>')
    end

    it 'merges spots saved with a two-letter state code into the full-name group' do
      create(:spot, :public, name: 'Gulf Pier', state: 'AL')
      create(:spot, :public, name: 'Mobile Bay Jetty', state: 'Alabama')

      get public_spots_path

      expect(response.body).to include('Alabama Fishing Spots')
      expect(response.body).not_to include('AL Fishing Spots')
      expect(response.body.scan('id="state-alabama"').size).to eq(1)
    end

    it 'omits the letter nav when only one state group exists' do
      create(:spot, :public, name: 'Lone Spot', state: 'Ohio')

      get public_spots_path

      expect(response.body).not_to include('m3-public-letter-nav')
    end
  end

  describe 'GET /fishing-spots/:slug (show)' do
    let!(:spot) do
      create(:spot, :public, name: 'Rocky Point', text: 'Great for halibut.', lat: 34.0083, long: -118.4988)
    end

    it 'renders a public spot with SEO tags and fuzzed coordinates' do
      get public_spot_path(spot.slug)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('<link rel="canonical"')
      expect(response.body).to include('property="og:url"')
      expect(response.body).to include('"@type":"Place"')
      expect(response.body).to include('BreadcrumbList')
      # Fuzzed (rounded) coords present, exact coords never rendered.
      expect(response.body).to include(spot.display_lat(nil).to_s)
      expect(response.body).not_to include('34.0083')
      expect(response.body).not_to include('-118.4988')
    end

    # S2F-090/S2F-091: bite reports are crew news on the members' spot page
    # only. Not even the spot's owner or a follower of the reporter, who both
    # see it there, sees it on a public or crawlable page.
    it 'never shows bite reports or the bite report form' do
      angler = create(:user)
      follower = create(:user).tap { |user| user.follow(angler) }
      owner = create(:user).tap { |user| spot.users << user }
      spot.update!(city: 'Malibu', state: 'California')
      create(:spot_report, user: angler, spot:, bite: :hot, note: 'BITE-REPORT-NOTE', ice_thickness_in: 6.5)
      pages = [public_spot_path(spot.slug), public_spots_path, public_spots_state_path('california'),
               public_spots_city_path('california', 'malibu'), '/sitemap.xml']

      [nil, angler, owner, follower].each do |viewer|
        sign_in viewer if viewer
        pages.each do |path|
          get path

          expect(response).to have_http_status(:ok), "GET #{path} answered #{response.status}"
          expect(response.body).not_to include('How was it?', 'bite_reports', 'BITE-REPORT-NOTE',
                                               'Your bite reports here', 'Recent bite reports', 'angler-reported')
        end
      end
    end

    it 'renders exact coordinates and a plain Location label for a verified house spot' do
      spot.update!(verified: true)

      get public_spot_path(spot.slug)

      expect(response.body).to include('34.0083')
      expect(response.body).to include('Location:')
      expect(response.body).not_to include('Approximate area')
    end

    it 'lists species from public catches but never private/under-review catches or notes' do
      bass = create(:fish, name: 'Largemouth Bass')
      pike = create(:fish, name: 'Northern Pike')
      owner = spot.users.first || create(:user)
      create(:catch, :public, spot: spot, fish: bass, user: owner, notes: 'behind the secret boulder')
      create(:catch, spot: spot, fish: pike, user: owner) # private catch

      get public_spot_path(spot.slug)

      expect(response.body).to include('Largemouth Bass')
      expect(response.body).to include(fish_page_path('largemouth-bass'))
      expect(response.body).not_to include('Northern Pike')
      expect(response.body).not_to include('behind the secret boulder')
    end

    it 'redirects (never 200s) for a private spot slug' do
      private_spot = create(:spot, name: 'Secret Hole')
      private_spot.update_column(:slug, 'secret-hole')

      get public_spot_path('secret-hole')

      expect(response).to have_http_status(:not_found)
      expect(response.body).to include('it may have moved or never existed')
    end

    it 'redirects for a shared (non-public) spot slug' do
      shared_spot = create(:spot, :shared, name: 'Shared Hole')
      shared_spot.update_column(:slug, 'shared-hole')

      get public_spot_path('shared-hole')

      expect(response).to have_http_status(:not_found)
    end

    it 'redirects for an under-review (reported) public spot' do
      create(:report, reportable: spot)

      get public_spot_path(spot.slug)

      expect(response).to have_http_status(:not_found)
    end

    it 'does not resolve a numeric id as a slug' do
      get public_spot_path(spot.id)

      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'GET /fishing-spots/map' do
    it 'renders publicly for a guest' do
      get public_spots_map_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('data-controller="us-map"')
      expect(response.body).to include('data-us-map-show-coords-value="false"')
    end

    it 'flags coord display for a signed-in user' do
      sign_in create(:user)

      get public_spots_map_path

      expect(response.body).to include('data-us-map-show-coords-value="true"')
    end
  end

  describe 'GET /fishing-spots/map_data' do
    it 'serves publicly listed spots with fuzzed coordinates only' do
      public_spot = create(:spot, :public, name: 'Rocky Point', lat: 34.0083, long: -118.4988)
      create(:spot, name: 'Private Hole')
      create(:spot, :shared, name: 'Shared Hole')
      reported = create(:spot, :public, name: 'Reported Hole')
      create(:report, reportable: reported)

      get public_spots_map_data_path

      expect(response).to have_http_status(:ok)
      spots = response.parsed_body
      expect(spots.pluck('name')).to eq(['Rocky Point'])
      expect(spots.first['slug']).to eq(public_spot.slug)
      # Fuzzed (rounded) coords, exact coords never serialized — for anyone.
      expect(spots.first['lat']).to eq(public_spot.display_lat(nil))
      expect(spots.first['lng']).to eq(public_spot.display_long(nil))
      expect(response.body).not_to include('34.0083')
      expect(response.body).not_to include('-118.4988')
    end

    it 'serves exact coordinates for verified house spots' do
      create(:spot, :public, verified: true, name: 'City Pier', lat: 34.0083, long: -118.4988)

      get public_spots_map_data_path

      spot = response.parsed_body.first
      # Must be JSON numbers, not strings — the map JS drops non-numeric coords
      # (raw decimal columns serialize as strings; regression for prod markers).
      expect(spot['lat']).to eq(34.0083)
      expect(spot['lng']).to eq(-118.4988)
      expect(spot['verified']).to be(true)
    end

    it 'stays fuzzed for a signed-in user' do
      create(:spot, :public, lat: 34.0083, long: -118.4988)
      sign_in create(:user)

      get public_spots_map_data_path

      expect(response.body).not_to include('34.0083')
      expect(response.body).not_to include('-118.4988')
    end
  end

  describe 'GET /fishing-spots/state/:state' do
    it 'lists public spots in the state and disambiguates from :slug' do
      create(:spot, :public, name: 'Lake Erie Access', state: 'Ohio')

      get public_spots_state_path('ohio')

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Lake Erie Access')
      expect(response.body).to include('Ohio')
    end

    it '404-redirects an unknown state' do
      get public_spots_state_path('atlantis')

      expect(response).to have_http_status(:not_found)
    end
  end
end
