# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Fish (species pages)', type: :request do
  describe 'GET /fish' do
    it 'renders publicly and lists species grouped by water type' do
      create(:fish, name: 'Largemouth Bass', water_type: 'freshwater')
      create(:fish, name: 'Red Drum', water_type: 'saltwater')

      get fish_index_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Largemouth Bass')
      expect(response.body).to include('Red Drum')
      expect(response.body).to include('Freshwater Fish')
    end
  end

  describe 'GET /fish/:slug' do
    let!(:fish) do
      create(:fish, name: 'Largemouth Bass', water_type: 'freshwater',
                    common_baits: 'Plastic worms, crankbaits', fishing_techniques: 'Topwater at dawn')
    end

    it 'renders a species page with catalog facts and FAQ structured data' do
      get fish_page_path('largemouth-bass')

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('How to Catch Largemouth Bass')
      expect(response.body).to include('Plastic worms, crankbaits')
      expect(response.body).to include('"@type":"FAQPage"')
      expect(response.body).to include('<link rel="canonical"')
    end

    it 'returns a real 404 (not a redirect) for an unknown species' do
      get fish_page_path('loch-ness-monster')

      expect(response).to have_http_status(:not_found)
      expect(response.body).to include('it may have moved or never existed')
    end

    it 'lists only publicly-listed spots with public, non-under-review catches' do
      public_spot = create(:spot, :public, name: 'Bass Lake')
      private_spot = create(:spot, name: 'Hidden Pond')
      create(:catch, :public, spot: public_spot, fish: fish, user: create(:user))
      create(:catch, :public, spot: private_spot, fish: fish, user: create(:user))

      get fish_page_path('largemouth-bass')

      expect(response.body).to include('Bass Lake')
      expect(response.body).not_to include('Hidden Pond')
    end

    it 'excludes spots whose catch of the species is under review' do
      public_spot = create(:spot, :public, name: 'Flagged Lake')
      reported = create(:catch, :public, spot: public_spot, fish: fish, user: create(:user))
      create(:report, reportable: reported)

      get fish_page_path('largemouth-bass')

      expect(response.body).not_to include('Flagged Lake')
    end
  end
end
