# frozen_string_literal: true

require 'rails_helper'

# S2F-101: what the smart catch form prefilled, and whether a saved catch kept it.
RSpec.describe SmartCatchPrefill do
  def prefill_params(hash)
    ActionController::Parameters.new(prefill: hash)[:prefill]
  end

  describe '.from_params' do
    it 'reads the prefilled spot id and bait from a well-formed prefill hash' do
      prefill = described_class.from_params(prefill_params(spot_id: '12', bait: 'Wacky Senko', other: 'ignored'))

      expect(prefill).to have_attributes(spot_id: '12', bait: 'Wacky Senko')
      expect(prefill.to_h).to eq(spot_id: '12', bait: 'Wacky Senko')
    end

    it 'accepts empty strings for a spot or bait that was not prefilled' do
      expect(described_class.from_params(prefill_params(spot_id: '', bait: '')))
        .to have_attributes(spot_id: '', bait: '')
    end

    it 'ignores a missing, non-hash, lone-key or non-string prefill' do
      expect(described_class.from_params(nil)).to be_nil
      expect(described_class.from_params('junk')).to be_nil
      expect(described_class.from_params(%w[1 2])).to be_nil
      expect(described_class.from_params(prefill_params(spot_id: '12'))).to be_nil
      expect(described_class.from_params(prefill_params(bait: 'Wacky Senko'))).to be_nil
      expect(described_class.from_params(prefill_params(spot_id: ['12'], bait: 'x'))).to be_nil
      expect(described_class.from_params(prefill_params(spot_id: '12', bait: { a: 'x' }))).to be_nil
    end
  end

  describe '.from_catch' do
    it 'records the spot and bait a new catch opened with, as strings' do
      spot = create(:spot)
      catch_record = build(:catch, spot: spot, bait_used: 'Chatterbait')

      expect(described_class.from_catch(catch_record).to_h).to eq(spot_id: spot.id.to_s, bait: 'Chatterbait')
      expect(described_class.from_catch(build(:catch, :spotless, bait_used: nil)).to_h).to eq(spot_id: '', bait: '')
    end
  end

  describe '#logged_via_for' do
    let(:spot) { create(:spot) }
    let(:prefill) { described_class.new(spot_id: spot.id.to_s, bait: 'Wacky Senko') }

    it 'is smart_form_kept when the saved spot and stripped bait equal the prefill' do
      expect(prefill.logged_via_for(build(:catch, spot: spot, bait_used: 'Wacky Senko'))).to eq('smart_form_kept')
      expect(prefill.logged_via_for(build(:catch, spot: spot, bait_used: '  Wacky Senko '))).to eq('smart_form_kept')
      spot_only = described_class.new(spot_id: spot.id.to_s, bait: ' ')
      expect(spot_only.logged_via_for(build(:catch, spot: spot, bait_used: nil))).to eq('smart_form_kept')
    end

    it 'is smart_form_changed when the spot or the bait differs' do
      expect(prefill.logged_via_for(build(:catch, spot: create(:spot), bait_used: 'Wacky Senko')))
        .to eq('smart_form_changed')
      expect(prefill.logged_via_for(build(:catch, :spotless, bait_used: 'Wacky Senko'))).to eq('smart_form_changed')
      expect(prefill.logged_via_for(build(:catch, spot: spot, bait_used: 'wacky senko'))).to eq('smart_form_changed')
      expect(prefill.logged_via_for(build(:catch, spot: spot, bait_used: nil))).to eq('smart_form_changed')
    end
  end
end
