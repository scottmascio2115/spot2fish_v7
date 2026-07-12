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
      expect(spots.map { |s| s['name'] }).to eq(['Rocky Point'])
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
      expect(spot['lat'].to_f).to eq(34.0083)
      expect(spot['lng'].to_f).to eq(-118.4988)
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
