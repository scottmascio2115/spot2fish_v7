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
end
