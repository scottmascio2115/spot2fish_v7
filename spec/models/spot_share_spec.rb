# frozen_string_literal: true

require 'rails_helper'

RSpec.describe SpotShare, type: :model do
  it 'is valid with a spot and a user' do
    expect(build(:spot_share)).to be_valid
  end

  it 'belongs to a spot and a user' do
    share = create(:spot_share)
    expect(share.spot).to be_a(Spot)
    expect(share.user).to be_a(User)
  end

  it 'forbids sharing the same spot with the same user twice' do
    spot = create(:spot)
    user = create(:user)
    create(:spot_share, spot: spot, user: user)

    dup = build(:spot_share, spot: spot, user: user)

    expect(dup).not_to be_valid
  end

  it 'is destroyed when its spot is destroyed' do
    share = create(:spot_share)
    expect { share.spot.destroy }.to change(described_class, :count).by(-1)
  end

  it 'is removed from a user shared_spots when destroyed' do
    user = create(:user)
    spot = create(:spot, :shared)
    create(:spot_share, spot: spot, user: user)

    expect(user.shared_spots).to include(spot)
  end
end
