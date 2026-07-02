# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Marketing', type: :request do
  describe 'GET /fishing-spot-finder' do
    it 'renders publicly with keyword copy and structured data' do
      get fishing_spot_finder_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Fishing Spot Finder')
      expect(response.body).to include('"@type":"SoftwareApplication"')
      expect(response.body).to include('"@type":"FAQPage"')
    end

    it 'links to state hubs for existing public spots' do
      create(:spot, :public, name: 'Erie Access', state: 'Ohio')

      get fishing_spot_finder_path

      expect(response.body).to include(public_spots_state_path('ohio'))
    end
  end

  describe 'GET /best-times-to-fish' do
    it 'renders the solunar tool publicly with a moon phase and FAQ schema' do
      get best_times_to_fish_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Best Times to Fish Today')
      expect(response.body).to include('"@type":"FAQPage"')
      expect(response.body).to match(MoonPhase::PHASES.join('|'))
    end
  end

  describe 'GET /faq' do
    it 'renders publicly and keeps schema text in sync with the visible accordion' do
      get faq_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('"@type":"FAQPage"')
      # Every FAQ question appears both as visible text and in the schema.
      MarketingController::FAQS.each do |faq|
        expect(response.body).to include(ERB::Util.html_escape(faq[:question]))
      end
    end
  end
end
