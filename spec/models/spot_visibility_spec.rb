# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Spot, 'visibility', type: :model do
  let(:owner)  { create(:user) }
  let(:viewer) { create(:user) }

  describe 'visibility enum' do
    it 'defaults a new spot to private' do
      expect(described_class.new).to be_private_spot
    end

    it 'maps the three states' do
      expect(described_class.visibilities).to eq('private_spot' => 0, 'shared' => 1, 'public_spot' => 2)
    end
  end

  describe '#owned_by?' do
    it 'is true only for an associated user' do
      spot = create(:spot, users: [owner])
      expect(spot.owned_by?(owner)).to be(true)
      expect(spot.owned_by?(viewer)).to be(false)
      expect(spot.owned_by?(nil)).to be(false)
    end
  end

  describe '.public_spots' do
    it 'returns only public spots' do
      public_spot = create(:spot, :public, users: [owner])
      create(:spot, users: [owner]) # private

      expect(described_class.public_spots).to contain_exactly(public_spot)
    end
  end

  describe '.visible_to' do
    it 'includes owned, shared-with, and public spots only' do
      owned   = create(:spot, users: [owner])
      shared  = create(:spot, :shared, users: [create(:user)])
      public_ = create(:spot, :public, users: [create(:user)])
      hidden  = create(:spot, users: [create(:user)])
      create(:spot_share, spot: shared, user: owner)

      result = described_class.visible_to(owner)

      expect(result).to include(owned, shared, public_)
      expect(result).not_to include(hidden)
    end

    it 'does not return duplicate rows when a spot matches multiple conditions' do
      # owned AND public AND shared-with-owner would triple-join without distinct
      spot = create(:spot, :public, users: [owner])
      create(:spot_share, spot: spot, user: owner)

      expect(described_class.visible_to(owner).to_a.count(spot)).to eq(1)
    end
  end

  describe '#viewable_by?' do
    it 'is true for the owner of a private spot' do
      spot = create(:spot, users: [owner])
      expect(spot.viewable_by?(owner)).to be(true)
      expect(spot.viewable_by?(viewer)).to be(false)
    end

    it 'is true for a user a spot is shared with' do
      spot = create(:spot, :shared, users: [owner])
      create(:spot_share, spot: spot, user: viewer)

      expect(spot.viewable_by?(viewer)).to be(true)
    end

    it 'is true for anyone on a public spot' do
      spot = create(:spot, :public, users: [owner])
      expect(spot.viewable_by?(viewer)).to be(true)
    end
  end

  describe '#display_lat/#display_long' do
    let(:spot) { create(:spot, :public, users: [owner], verified: false, lat: 41.882135, long: -71.321020) }

    it 'returns exact coords to the owner' do
      expect(spot.display_lat(owner)).to eq(spot.lat)
      expect(spot.display_long(owner)).to eq(spot.long)
    end

    it 'rounds coords (~1mi) for a non-owner viewing a user public spot' do
      expect(spot.display_lat(viewer)).to eq(41.88)
      expect(spot.display_long(viewer)).to eq(-71.32)
    end

    it 'returns exact coords to a user the spot is shared with' do
      create(:spot_share, spot: spot, user: viewer)
      expect(spot.display_lat(viewer)).to eq(spot.lat)
    end

    it 'returns exact coords to anyone for a verified public spot (house access point)' do
      house = create(:spot, :public, verified: true, lat: 41.882135, long: -71.321020)
      expect(house.display_lat(viewer)).to eq(house.lat)
      expect(house.display_lat(nil)).to eq(house.lat)
      expect(house.display_long(nil)).to eq(house.long)
    end

    it 'keeps rounding a verified spot that is not public' do
      hidden = create(:spot, verified: true, users: [owner], lat: 41.882135, long: -71.321020)
      expect(hidden.display_lat(viewer)).to eq(41.88)
    end
  end

  # The ownership and sharing checks run once per card on list pages, which
  # preload the associations: they must answer from what is loaded, with no
  # query, and answer the same as the query would.
  describe 'ownership and sharing read from preloaded associations' do
    include QueryCounter

    let(:other) { create(:user) }
    let!(:spot) { create(:spot, users: [owner]) }

    # The anglers are created lazily: make them before any query is counted.
    before { viewer }

    def answers(spot)
      [spot.owned_by?(owner), spot.owned_by?(viewer), spot.viewable_by?(viewer), spot.display_lat(viewer) == spot.lat]
    end

    it 'asks the database when nothing is loaded' do
      fresh = described_class.find(spot.id)

      expect(fresh.owned_by?(owner)).to be(true)
      expect(described_class.find(spot.id).owned_by?(viewer)).to be(false)
      expect(count_queries { described_class.find(spot.id).owned_by?(owner) }).to eq(2)
    end

    it 'answers from loaded user_spots without a query' do
      loaded = described_class.includes(:user_spots, :spot_shares).find(spot.id)

      expect(count_queries { expect(answers(loaded)).to eq([true, false, false, false]) }).to eq(0)
    end

    it 'answers from loaded users without a query' do
      loaded = described_class.includes(:spot_shares).find(spot.id)
      loaded.users.load

      expect(loaded.user_spots).not_to be_loaded
      expect(count_queries { expect(answers(loaded)).to eq([true, false, false, false]) }).to eq(0)
    end

    it 'finds a share in loaded spot_shares without a query' do
      create(:spot_share, spot: spot, user: viewer)
      loaded = described_class.includes(:user_spots, :spot_shares).find(spot.id)

      expect(count_queries { expect(answers(loaded)).to eq([true, false, true, true]) }).to eq(0)
    end

    it 'does not take a share with someone else for a share with the viewer' do
      create(:spot_share, spot: spot, user: other)
      loaded = described_class.includes(:user_spots, :spot_shares).find(spot.id)

      expect(answers(loaded)).to eq([true, false, false, false])
      expect(answers(described_class.find(spot.id))).to eq([true, false, false, false])
    end
  end

  describe '.visible_to with several owners and shares' do
    it 'returns the spot once, however many rows the joins produce' do
      spot = create(:spot, :public, users: [owner, create(:user)])
      create(:spot_share, spot: spot, user: owner)
      create(:spot_share, spot: spot, user: viewer)

      expect(described_class.visible_to(owner).to_a.count(spot)).to eq(1)
    end
  end
end
