# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Spot, '.near', type: :model do
  # A reference point in SW Florida; distances below are relative to it.
  let(:ref_lat) { 26.7000 }
  let(:ref_lng) { -82.2600 }

  def near(radius_meters = 80_467)
    described_class.near(ref_lat, ref_lng, radius_meters)
  end

  it 'returns spots inside the radius and excludes those outside' do
    close = create(:spot, lat: 26.7010, long: -82.2610, name: 'Close')
    create(:spot, lat: 47.6000, long: -122.3300, name: 'Seattle') # thousands of miles away

    expect(near).to include(close)
    expect(near.map(&:name)).not_to include('Seattle')
  end

  it 'exposes a computed distance (meters) on each row' do
    create(:spot, lat: 26.7010, long: -82.2610)

    spot = near.first
    expect(spot.distance).to be_present
    expect(spot.distance.to_f).to be < 1_000 # well under 1km
  end

  it 'orders nearest first' do
    create(:spot, lat: 26.8000, long: -82.2600, name: 'Further') # ~7 miles north
    create(:spot, lat: 26.7005, long: -82.2605, name: 'Nearer')  # a few hundred metres

    expect(near.map(&:name).first(2)).to eq(%w[Nearer Further])
  end

  it 'tightens results when the radius shrinks' do
    create(:spot, lat: 26.8000, long: -82.2600, name: 'SevenMiles') # ~11km away

    expect(near(80_467)).to be_present
    expect(near(1_000)).to be_empty # 1km radius excludes it
  end
end
