# frozen_string_literal: true

require 'rails_helper'

RSpec.describe LocationGeocoder do
  around do |example|
    original = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    example.run
  ensure
    Rails.cache = original
  end

  before do
    Geocoder::Lookup::Test.add_stub('tampa', [{ 'coordinates' => [27.95, -82.46] }])
    Geocoder::Lookup::Test.add_stub('nowhereville', [])
  end

  it 'returns coordinates for a known location' do
    expect(described_class.coords_for('Tampa')).to eq(lat: 27.95, lng: -82.46)
  end

  it 'normalizes case and whitespace before searching' do
    expect(described_class.coords_for("  TAMPA \n")).to eq(lat: 27.95, lng: -82.46)
  end

  it 'returns nil for blank input without searching' do
    expect(Geocoder).not_to receive(:search)
    expect(described_class.coords_for('   ')).to be_nil
    expect(described_class.coords_for(nil)).to be_nil
  end

  it 'returns nil when the location is not found' do
    expect(described_class.coords_for('nowhereville')).to be_nil
  end

  it 'caches hits so repeat queries skip the geocoder' do
    described_class.coords_for('tampa')

    expect(Geocoder).not_to receive(:search)
    expect(described_class.coords_for('Tampa ')).to eq(lat: 27.95, lng: -82.46)
  end

  it 'caches misses so repeat unknown queries skip the geocoder' do
    described_class.coords_for('nowhereville')

    expect(Geocoder).not_to receive(:search)
    expect(described_class.coords_for('nowhereville')).to be_nil
  end
end
