# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Sitemap', type: :request do
  describe 'GET /sitemap.xml' do
    it 'lists public spot pages, hubs, and marketing pages' do
      public_spot = create(:spot, :public, name: 'Pier 60', state: 'Florida', city: 'Clearwater')

      get '/sitemap.xml'

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq('application/xml')
      body = response.body
      expect(body).to include(public_spot_url(public_spot.slug))
      expect(body).to include(public_spots_state_url('florida'))
      expect(body).to include(fishing_spot_finder_url)
      expect(body).to include(faq_url)
    end

    it 'lists species pages and the solunar tool' do
      create(:fish, name: 'Largemouth Bass')

      get '/sitemap.xml'

      expect(response.body).to include(fish_index_url)
      expect(response.body).to include(fish_page_url('largemouth-bass'))
      expect(response.body).to include(best_times_to_fish_url)
    end

    it 'never lists private spots or the auth-gated /spots index' do
      private_spot = create(:spot, name: 'Hidden Cove')
      private_spot.update_column(:slug, 'hidden-cove')

      get '/sitemap.xml'

      expect(response.body).not_to include('hidden-cove')
      expect(response.body).not_to match(%r{<loc>[^<]*/spots</loc>})
    end

    it 'lists no shared catch' do
      create(:catch, :public, spot: create(:spot, :public, name: 'Pier 60'))

      get '/sitemap.xml'

      expect(response.body).to include('pier-60')
      expect(response.body).not_to match(%r{<loc>https?://[^/<]+/c/})
    end
  end
end
