# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Spot, type: :model do
  describe '.not_under_review' do
    it 'excludes spots with a pending report and re-includes them once dismissed' do
      clean = create(:spot)
      reported = create(:spot)
      report = create(:report, reportable: reported)

      expect(Spot.not_under_review).to contain_exactly(clean)

      report.dismissed!
      expect(Spot.not_under_review).to contain_exactly(clean, reported)
    end
  end

  describe '#under_review?' do
    it 'is true only while a pending report exists' do
      spot = create(:spot)
      expect(spot).not_to be_under_review
      report = create(:report, reportable: spot)
      expect(spot.reload).to be_under_review
      report.dismissed!
      expect(spot.reload).not_to be_under_review
    end
  end

  describe 'validations' do
    it 'requires a name' do
      spot = Spot.new(name: nil)
      expect(spot).not_to be_valid
      expect(spot.errors[:name]).to include("can't be blank")
    end

    it 'requires a lat' do
      spot = Spot.new(lat: nil)
      expect(spot).not_to be_valid
      expect(spot.errors[:lat]).to include("can't be blank")
    end

    it 'requires a long' do
      spot = Spot.new(long: nil)
      expect(spot).not_to be_valid
      expect(spot.errors[:long]).to include("can't be blank")
    end
  end

  describe 'state normalization' do
    it 'expands two-letter US codes to full names' do
      expect(build(:spot, state: 'FL').state).to eq('Florida')
      expect(build(:spot, state: 'al').state).to eq('Alabama')
    end

    it 'leaves full names, non-US regions, and blanks untouched' do
      expect(build(:spot, state: 'Florida').state).to eq('Florida')
      expect(build(:spot, state: 'Ontario').state).to eq('Ontario')
      expect(build(:spot, state: nil).state).to be_nil
    end
  end

  describe '#location_label' do
    it 'prefers city + state' do
      spot = build(:spot, city: 'Tampa', state: 'FL', location: 'somewhere')
      expect(spot.location_label).to eq('Tampa, Florida')
    end

    it 'falls back to the free-text location, then address' do
      expect(build(:spot, city: nil, state: nil, location: 'Boca Grande Pass').location_label)
        .to eq('Boca Grande Pass')
      expect(build(:spot, city: nil, state: nil, location: nil, address: '1 Pier Rd').location_label)
        .to eq('1 Pier Rd')
    end
  end

  describe 'reverse geocoding' do
    it 'enqueues GeocodeSpotJob when created without a city' do
      allow(GeocodeSpotJob).to receive(:perform_async)
      spot = create(:spot, city: nil, lat: 27.95, long: -82.46)
      expect(GeocodeSpotJob).to have_received(:perform_async).with(spot.id, refresh: false)
    end

    it 'does not enqueue when a city is already present' do
      allow(GeocodeSpotJob).to receive(:perform_async)
      create(:spot, city: 'Tampa', lat: 27.95, long: -82.46)
      expect(GeocodeSpotJob).not_to have_received(:perform_async)
    end

    context 'when an already-geocoded spot is edited' do
      let(:spot) { create(:spot, city: 'Tampa', state: 'Florida', country: 'United States', lat: 27.95, long: -82.46) }

      before do
        spot
        allow(GeocodeSpotJob).to receive(:perform_async)
      end

      it 'asks for a refresh when its coordinates move' do
        spot.update!(lat: 47.6, long: -122.3)

        expect(GeocodeSpotJob).to have_received(:perform_async).with(spot.id, refresh: true).once
      end

      it 'does not geocode on an unrelated update' do
        spot.update!(name: 'Renamed', text: 'New notes')

        expect(GeocodeSpotJob).not_to have_received(:perform_async)
      end

      it 'does not geocode when the coordinates are re-saved unchanged' do
        spot.update!(lat: spot.lat, long: spot.long)

        expect(GeocodeSpotJob).not_to have_received(:perform_async)
      end

      it 'trusts a location written in the same save as the move' do
        spot.update!(lat: 47.6, long: -122.3, city: 'Seattle', state: 'Washington')

        expect(GeocodeSpotJob).not_to have_received(:perform_async)
      end

      it 'leaves the display rounding for non-owners alone' do
        spot.update!(lat: 47.61234, long: -122.33456)

        expect(spot.display_lat(nil)).to eq(47.61)
        expect(spot.display_long(nil)).to eq(-122.33)
      end
    end
  end

  describe '.search_by_name' do
    let!(:bass_spot) { create(:spot, name: 'Bass Cove') }
    let!(:trout_spot) { create(:spot, name: 'Trout Run') }

    it 'matches names case-insensitively on a partial term' do
      expect(Spot.search_by_name('bass')).to contain_exactly(bass_spot)
    end

    it 'returns all spots when the query is blank' do
      expect(Spot.search_by_name('')).to match_array([bass_spot, trout_spot])
    end

    it 'returns all spots when the query is nil' do
      expect(Spot.search_by_name(nil)).to match_array([bass_spot, trout_spot])
    end

    it 'treats LIKE wildcards in the query as literal characters' do
      literal = create(:spot, name: 'Bass%')

      expect(Spot.search_by_name('Bass%')).to contain_exactly(literal)
    end
  end

  describe 'ordering' do
    let!(:older_spot) { create(:spot, name: 'Older') }
    let!(:newer_spot) { create(:spot, name: 'Newer') }

    it '.ordered returns spots newest first' do
      expect(Spot.ordered.to_a).to eq([newer_spot, older_spot])
    end

    it '.oldest_first returns spots oldest first' do
      expect(Spot.oldest_first.to_a).to eq([older_spot, newer_spot])
    end

    describe '.sorted' do
      it 'sorts oldest first when passed "oldest"' do
        expect(Spot.sorted('oldest').to_a).to eq([older_spot, newer_spot])
      end

      it 'defaults to newest first for any other value' do
        expect(Spot.sorted('newest').to_a).to eq([newer_spot, older_spot])
        expect(Spot.sorted(nil).to_a).to eq([newer_spot, older_spot])
      end
    end
  end
end
