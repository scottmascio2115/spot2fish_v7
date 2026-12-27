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

  # Saved in an order that is neither nearest-first nor its reverse, so rows
  # coming back in storage order (no ORDER BY) cannot pass by chance.
  it 'orders every spot by distance, whatever order they were saved in' do
    { 'Third' => 26.7300, 'First' => 26.7010, 'Fifth' => 26.7500, 'Second' => 26.7150,
      'Fourth' => 26.7400 }.each { |name, lat| create(:spot, lat: lat, long: -82.2600, name: name) }

    expect(near.map(&:name)).to eq(%w[First Second Third Fourth Fifth])
  end

  it 'tightens results when the radius shrinks' do
    create(:spot, lat: 26.8000, long: -82.2600, name: 'SevenMiles') # ~11km away

    expect(near(80_467)).to be_present
    expect(near(1_000)).to be_empty # 1km radius excludes it
  end

  # The caller chooses the reference point, so an exact distance (or the radius
  # cut-off, or the ordering) would let anyone triangulate a honey hole that
  # every other surface only shows rounded to ~0.7 mi.
  describe 'location privacy' do
    let(:ref_lat) { 26.704900 }
    let(:ref_lng) { -82.264900 }

    it "measures to an unverified spot's approximate coordinates, not its exact ones" do
      spot = create(:spot, :public, lat: ref_lat, long: ref_lng) # reference sits exactly on the spot
      shown = described_class.near(spot.display_lat(nil), spot.display_long(nil), 80_467).first

      expect(near.first.distance.to_f).to be > 500 # exact distance would be 0
      expect(shown.distance.to_f).to be < 1 # zero at the rounded point everyone is shown
    end

    it 'applies the radius cut-off to the approximate coordinates too' do
      create(:spot, :public, lat: ref_lat, long: ref_lng)

      expect(near(100)).to be_empty
    end

    it 'still measures exactly to a verified public access point' do
      create(:spot, :public, verified: true, lat: ref_lat, long: ref_lng)

      expect(near.first.distance.to_f).to be < 1
    end

    it 'never treats a verified flag on a non-public spot as exact' do
      create(:spot, verified: true, visibility: :private_spot, lat: ref_lat, long: ref_lng)

      expect(near.first.distance.to_f).to be > 500
    end
  end
end
