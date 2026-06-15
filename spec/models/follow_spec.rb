# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Follow, type: :model do
  it 'is valid between two different users' do
    expect(build(:follow)).to be_valid
  end

  it 'forbids following yourself' do
    user = create(:user)
    follow = build(:follow, follower: user, followed: user)

    expect(follow).not_to be_valid
    expect(follow.errors[:followed_id]).to be_present
  end

  it 'forbids duplicate follows' do
    follower = create(:user)
    followed = create(:user)
    create(:follow, follower: follower, followed: followed)

    dup = build(:follow, follower: follower, followed: followed)

    expect(dup).not_to be_valid
  end
end
