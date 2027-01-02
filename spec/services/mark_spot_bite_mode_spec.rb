# frozen_string_literal: true

require 'rails_helper'

RSpec.describe MarkSpotBiteMode do
  let(:user) { create(:user) }
  let(:lat) { 26.7 }
  let(:long) { -82.26 }

  # One meter of latitude is about 0.000009 degrees.
  def spot_at(meters_north, owners: [user], **)
    create(:spot, users: owners, lat: lat + (meters_north * 0.00000898), long: long, **)
  end

  def nearby = described_class.saved_spot_near(user, lat, long)

  def turn_off(flag)
    allow(FeatureFlag).to receive(:enabled?).and_call_original
    allow(FeatureFlag).to receive(:enabled?).with(flag, user).and_return(false)
  end

  it 'finds a saved spot just inside 100 meters, and none just outside' do
    spot_at(105)
    expect(nearby).to be_nil

    inside = spot_at(95)
    expect(nearby).to eq(inside)
  end

  it 'measures east and west too' do
    create(:spot, users: [user], lat: lat, long: long + 0.0015)

    expect(nearby).to be_nil
  end

  it 'picks the nearest of several, whatever order they were saved in' do
    spot_at(60)
    nearest = spot_at(-10)
    spot_at(30)

    expect(nearby).to eq(nearest)
  end

  it 'finds a spot the angler owns together with someone else' do
    together = spot_at(5, owners: [create(:user), user])

    expect(nearby).to eq(together)
  end

  it "never finds another angler's spot, public or shared with this one" do
    other = create(:user)
    spot_at(0, owners: [other], visibility: :public_spot)
    spot_at(0, owners: [other], visibility: :shared, shared_users: [user])

    expect(nearby).to be_nil
  end

  %i[mark_spot_bite_mode bite_mode].each do |flag|
    it "is off, and finds nothing, without the #{flag} flag" do
      spot_at(0)
      turn_off(flag)

      expect(described_class.enabled?(user)).to be(false)
      expect(nearby).to be_nil
    end
  end

  it 'is on with both flags' do
    expect(described_class.enabled?(user)).to be(true)
  end
end
