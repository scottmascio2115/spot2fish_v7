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

  # The notification callback is guarded by `unless Rails.env.test?`, so each
  # example pre-creates its users under the normal test guard, then flips the env
  # only for the follow it's asserting on (otherwise user-creation would fire real
  # async welcome-email jobs).
  describe 'first-follower notification' do
    it 'emails the followed member on their very first follower' do
      followed = create(:user)
      follower = create(:user)

      allow(Rails.env).to receive(:test?).and_return(false)
      expect(FirstFollowerEmailJob).to receive(:perform_async)

      create(:follow, follower: follower, followed: followed)
    end

    it 'does not email again on a second follower' do
      followed = create(:user)
      first    = create(:user)
      second   = create(:user)
      create(:follow, follower: first, followed: followed)

      allow(Rails.env).to receive(:test?).and_return(false)
      expect(FirstFollowerEmailJob).not_to receive(:perform_async)

      create(:follow, follower: second, followed: followed)
    end

    it 'does not email a member who opted out of emails' do
      followed = create(:user, email_enrolled: false)
      follower = create(:user)

      allow(Rails.env).to receive(:test?).and_return(false)
      expect(FirstFollowerEmailJob).not_to receive(:perform_async)

      create(:follow, follower: follower, followed: followed)
    end
  end
end
