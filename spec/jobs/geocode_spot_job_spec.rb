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

  it 'no-ops when the spot no longer exists' do
    expect { described_class.new.perform(-1) }.not_to raise_error
  end
end
