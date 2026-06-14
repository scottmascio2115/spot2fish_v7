# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Spot, type: :model do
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
