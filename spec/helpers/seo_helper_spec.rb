# frozen_string_literal: true

require 'rails_helper'

RSpec.describe SeoHelper, type: :helper do
  describe '#page_title' do
    it 'returns the brand default when no title is set' do
      expect(helper.page_title).to eq(SeoHelper::DEFAULT_TITLE)
    end

    it 'brands a per-page title set via content_for' do
      helper.content_for(:title, 'Rocky Point Fishing')

      expect(helper.page_title).to eq('Rocky Point Fishing | Spot2Fish')
    end
  end

  describe '#place_schema' do
    let(:spot) do
      create(:spot, :public, name: 'rocky point', text: 'Halibut heaven.',
                             lat: 34.0083, long: -118.4988, city: 'Malibu', state: 'California')
    end

    it 'uses fuzzed coordinates, never the exact lat/long' do
      schema = helper.place_schema(spot)

      expect(schema[:geo][:latitude]).to eq(spot.display_lat(nil))
      expect(schema[:geo][:latitude]).not_to eq(34.0083)
      expect(schema[:@type]).to eq('Place')
      expect(schema[:name]).to eq('Rocky Point')
    end

    it 'includes a postal address when the spot is geocoded' do
      schema = helper.place_schema(spot)

      expect(schema[:address]).to include(addressLocality: 'Malibu', addressRegion: 'California')
    end
  end

  describe '#faq_page_schema' do
    it 'maps each FAQ into a Question/Answer node' do
      faqs = [{ question: 'Where can I fish?', answer: 'Near you.' }]

      schema = helper.faq_page_schema(faqs)

      expect(schema[:@type]).to eq('FAQPage')
      expect(schema[:mainEntity].first).to include(
        '@type': 'Question',
        name: 'Where can I fish?',
        acceptedAnswer: { '@type': 'Answer', text: 'Near you.' }
      )
    end
  end

  describe '#json_ld' do
    it 'renders a valid application/ld+json script tag' do
      html = helper.json_ld({ '@type': 'Thing' })

      expect(html).to include('type="application/ld+json"')
      expect(html).to include('"@type":"Thing"')
    end
  end
end
