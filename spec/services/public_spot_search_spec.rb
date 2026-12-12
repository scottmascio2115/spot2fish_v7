# frozen_string_literal: true

require 'rails_helper'

RSpec.describe PublicSpotSearch do
  let(:viewer)   { create(:user) }
  let(:stranger) { create(:user) }

  before do
    Geocoder::Lookup::Test.add_stub('tampa', [{ 'coordinates' => [27.95, -82.46] }])
    Geocoder::Lookup::Test.add_stub('atlantis', [])
  end

  def search(params)
    described_class.new(viewer, params)
  end

  describe '#coords' do
    it 'uses explicit lat/lng when present' do
      expect(search(lat: '27.95', lng: '-82.46').coords).to eq(lat: 27.95, lng: -82.46)
    end

    it 'prefers explicit coordinates over a typed query' do
      expect(search(lat: '10.0', lng: '20.0', q: 'tampa').coords).to eq(lat: 10.0, lng: 20.0)
    end

    it 'forward-geocodes a typed query when no coordinates are given' do
      expect(search(q: 'tampa').coords).to eq(lat: 27.95, lng: -82.46)
    end

    it 'is nil for malformed coordinates' do
      expect(search(lat: 'junk', lng: 'junk').coords).to be_nil
    end

    it 'is nil when nothing was searched' do
      expect(search({}).coords).to be_nil
    end
  end

  describe '#geocode_failed?' do
    it 'is true when the typed location cannot be geocoded' do
      expect(search(q: 'atlantis').geocode_failed?).to be(true)
    end

    it 'is false for a successful geocode' do
      expect(search(q: 'tampa').geocode_failed?).to be(false)
    end

    it 'is false when nothing was searched' do
      expect(search({}).geocode_failed?).to be(false)
    end
  end

  describe '#results' do
    let!(:tampa_spot)   { create(:spot, :public, users: [stranger], name: 'Tampareef Flats', lat: 27.96, long: -82.45) }
    let!(:orlando_spot) do
      create(:spot, :public, users: [stranger], name: 'Orlandolake Point', lat: 28.54, long: -81.38)
    end

    it 'returns only spots within the radius, nearest first, when located' do
      results = search(lat: '27.95', lng: '-82.46').results

      expect(results).to eq([tampa_spot])
      expect(results.first.distance).to be_positive # earthdistance alias for "mi away" labels
    end

    it 'browses all public spots newest-first when not located' do
      expect(search({}).results).to eq([orlando_spot, tampa_spot])
    end

    it 'excludes the viewer’s own spots and non-public spots' do
      create(:spot, :public, users: [viewer], name: 'Own Public Reef', lat: 27.95, long: -82.46)
      create(:spot, users: [stranger], name: 'Private Reef', lat: 27.95, long: -82.46)

      expect(search(lat: '27.95', lng: '-82.46').results).to eq([tampa_spot])
    end
  end

  describe 'the search radius' do
    it 'is 80,467 metres (50 miles)' do
      expect(described_class::RADIUS_METERS).to eq(80_467)
    end
  end

  describe '#coords with half a location' do
    it 'ignores a latitude without a longitude, and the reverse, and falls back to the typed query' do
      expect(search(lat: '27.95').coords).to be_nil
      expect(search(lng: '-82.46').coords).to be_nil
      expect(search(lat: '27.95', q: 'tampa').coords).to eq(lat: 27.95, lng: -82.46)
    end

    it 'geocodes a typed query once, however often the result is read' do
      allow(LocationGeocoder).to receive(:coords_for).and_call_original
      lookup = search(q: 'atlantis')

      3.times { lookup.coords }
      lookup.geocode_failed?

      expect(LocationGeocoder).to have_received(:coords_for).once
    end
  end
end
