# frozen_string_literal: true

require 'rails_helper'

RSpec.describe GeocodeSpotJob do
  # Don't let the Spot after_commit auto-enqueue race with the direct calls below.
  before { allow(described_class).to receive(:perform_async) }

  it 'reverse-geocodes a spot missing a city' do
    spot = create(:spot, city: nil, state: nil, country: nil, lat: 27.95, long: -82.46)

    described_class.new.perform(spot.id)

    expect(spot.reload.city).to eq('Testville')
    expect(spot.state).to eq('Test State')
  end

  it 'leaves a spot that already has a city untouched' do
    spot = create(:spot, city: 'Tampa', lat: 27.95, long: -82.46)

    described_class.new.perform(spot.id)

    expect(spot.reload.city).to eq('Tampa')
  end

  context 'when refreshing a moved spot' do
    it 'replaces the stored location with the one for the new coordinates' do
      spot = create(:spot, city: 'Tampa', state: 'Florida', country: 'United States', lat: 47.6, long: -122.3)

      described_class.new.perform(spot.id, refresh: true)

      expect(spot.reload).to have_attributes(city: 'Testville', state: 'Test State', country: 'Testland')
    end

    it 'keeps the old location when the lookup finds nothing' do
      default_stub = Geocoder::Lookup::Test.read_stub('anywhere')
      Geocoder::Lookup::Test.set_default_stub([])
      spot = create(:spot, city: 'Tampa', state: 'Florida', country: 'United States', lat: 47.6, long: -122.3)

      described_class.new.perform(spot.id, refresh: true)

      expect(spot.reload).to have_attributes(city: 'Tampa', state: 'Florida', country: 'United States')
    ensure
      Geocoder::Lookup::Test.set_default_stub(default_stub)
    end

    it 'does not change the slug of a public spot' do
      spot = create(:spot, :public, name: 'Old Pier', city: 'Tampa', state: 'Florida', lat: 47.6, long: -122.3)
      slug = spot.slug

      described_class.new.perform(spot.id, refresh: true)

      expect(spot.reload.state).to eq('Test State')
      expect(spot.slug).to eq(slug)
    end

    it 'bumps updated_at so the public directory cache is rebuilt' do
      spot = create(:spot, :public, city: 'Tampa', state: 'Florida', lat: 47.6, long: -122.3)
      spot.update_column(:updated_at, 1.day.ago)

      described_class.new.perform(spot.id, refresh: true)

      expect(spot.reload.updated_at).to be > 1.minute.ago
    end
  end

  it 'no-ops when the spot no longer exists' do
    expect { described_class.new.perform(-1) }.not_to raise_error
  end
end
