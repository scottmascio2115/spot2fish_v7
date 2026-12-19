# frozen_string_literal: true

require 'rails_helper'

# "Want to try" (S2F-083): every read of the want_to_try_spots flag and the
# owner-only rule for the chip live in WantToTry.
RSpec.describe WantToTry do
  let(:owner) { create(:user) }
  let(:spot) { create(:spot, users: [owner], want_to_try: true) }

  def flag(on)
    allow(FeatureFlag).to receive(:enabled?).and_call_original
    allow(FeatureFlag).to receive(:enabled?).with(:want_to_try_spots, anything).and_return(on)
  end

  describe '.enabled?' do
    it 'reads want_to_try_spots for the given user' do
      allow(FeatureFlag).to receive(:enabled?).and_call_original

      expect(described_class.enabled?(owner)).to be(true)
      expect(FeatureFlag).to have_received(:enabled?).with(:want_to_try_spots, owner)
    end

    it 'is false when the flag is off for the user' do
      flag(false)

      expect(described_class.enabled?(owner)).to be(false)
    end

    it 'follows the environment value (admins only reaches admins)' do
      admin = create(:user, :admin)

      stub_const('ENV', ENV.to_h.merge('FEATURE_WANT_TO_TRY_SPOTS' => 'admins'))

      expect(described_class.enabled?(admin)).to be(true)
      expect(described_class.enabled?(owner)).to be(false)
      expect(described_class.enabled?(nil)).to be(false)
    end
  end

  describe '.chip?' do
    it 'chip? is true only for an owner with the flag on and a marked spot' do
      co_owner = create(:user)
      spot.users << co_owner
      unmarked = create(:spot, users: [owner], want_to_try: false)
      shared_with = create(:user)
      create(:spot_share, spot: spot, user: shared_with)

      expect(described_class.chip?(owner, spot)).to be(true)
      expect(described_class.chip?(co_owner, spot)).to be(true)
      expect(described_class.chip?(owner, unmarked)).to be(false)
      expect(described_class.chip?(shared_with, spot)).to be(false)
      expect(described_class.chip?(create(:user), spot)).to be(false)
      expect(described_class.chip?(nil, spot)).to be(false)
    end

    it 'is false for the owner of a marked spot when the flag is off' do
      flag(false)

      expect(described_class.chip?(owner, spot)).to be(false)
    end
  end

  describe '.filter' do
    let!(:marked) { create(:spot, users: [owner], want_to_try: true) }
    let!(:plain) { create(:spot, users: [owner], want_to_try: false) }

    it "narrows the scope to marked spots for 'want_to_try'" do
      expect(described_class.filter(owner.spots, 'want_to_try')).to contain_exactly(marked)
    end

    it 'returns the scope unchanged for any other value, blank or nil' do
      [nil, '', 'all', 'WANT_TO_TRY', 'want_to_try '].each do |param|
        expect(described_class.filter(owner.spots, param)).to contain_exactly(marked, plain)
      end
    end
  end

  # S2F-084: the first catch at a listed spot takes it off the list.
  describe '.clear_for_catch!' do
    include ActiveSupport::Testing::TimeHelpers

    let(:fish) { Fish.find_or_create_by!(name: 'Largemouth Bass') }

    around { |example| travel_to(Time.zone.local(2026, 12, 10, 12, 0, 0)) { example.run } }

    def sql_during
      queries = []
      callback = ->(*, payload) { queries << payload[:sql] unless payload[:name] == 'SCHEMA' }
      ActiveSupport::Notifications.subscribed(callback, 'sql.active_record') { yield }
      queries
    end

    def catch_at(target, user: owner) = create(:catch, user: user, spot: target, fish: fish)

    it 'clear_for_catch! clears only an own marked spot and returns whether it did' do
      co_owner = create(:user)
      spot.users << co_owner
      unmarked = create(:spot, users: [owner], want_to_try: false)
      stranger = create(:user)
      theirs = create(:spot, users: [stranger], want_to_try: true)
      foreign = build(:catch, user: owner, spot: theirs, fish: fish)

      expect(described_class.clear_for_catch!(foreign)).to be(false)
      expect(theirs.reload.want_to_try).to be(true)
      expect(described_class.clear_for_catch!(catch_at(unmarked))).to be(false)
      expect(unmarked.reload.want_to_try).to be(false)
      expect(described_class.clear_for_catch!(catch_at(nil))).to be(false)

      expect(described_class.clear_for_catch!(catch_at(spot, user: co_owner))).to be(true)
      expect(spot.reload.want_to_try).to be(false)
      expect(described_class.clear_for_catch!(catch_at(spot))).to be(false)
    end

    it 'does not bump the spot updated_at' do
      stamped = spot.updated_at
      travel 1.hour do
        described_class.clear_for_catch!(catch_at(spot))
      end

      expect(spot.reload).to have_attributes(want_to_try: false, updated_at: stamped)
    end

    it 'runs no query for a spot-less catch and one UPDATE for a spot' do
      spotless = build(:catch, user: owner, spot: nil, fish: fish)
      marked = build(:catch, user: owner, spot: spot, fish: fish)

      expect(sql_during { described_class.clear_for_catch!(spotless) }).to be_empty
      queries = sql_during { described_class.clear_for_catch!(marked) }
      expect(queries.grep(/\A\s*UPDATE/i).size).to eq(1)
      expect(queries.grep(/\A\s*SELECT/i)).to be_empty
    end

    it 'is false and leaves the mark when the flag is off for the angler' do
      flag(false)

      expect(described_class.clear_for_catch!(catch_at(spot))).to be(false)
      expect(spot.reload.want_to_try).to be(true)
    end
  end
end
