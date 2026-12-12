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

  # Engagement mail is switched off in the test environment
  # (config.x.engagement_mail), so each example creates its users with it off,
  # then turns it on only for the follow it asserts on (otherwise creating the
  # users would enqueue welcome-email jobs).
  describe 'first-follower notification' do
    it 'emails the followed member on their very first follower' do
      followed = create(:user)
      follower = create(:user)

      allow(ApplicationRecord).to receive(:engagement_mail_enabled?).and_return(true)
      expect { create(:follow, follower: follower, followed: followed) }.to have_enqueued_job(FirstFollowerEmailJob)
    end

    it 'does not email again on a second follower' do
      followed = create(:user)
      first    = create(:user)
      second   = create(:user)
      create(:follow, follower: first, followed: followed)

      allow(ApplicationRecord).to receive(:engagement_mail_enabled?).and_return(true)
      expect { create(:follow, follower: second, followed: followed) }.not_to have_enqueued_job(FirstFollowerEmailJob)
    end

    it 'does not email a member who opted out of emails' do
      followed = create(:user, email_enrolled: false)
      follower = create(:user)

      allow(ApplicationRecord).to receive(:engagement_mail_enabled?).and_return(true)
      expect { create(:follow, follower: follower, followed: followed) }.not_to have_enqueued_job(FirstFollowerEmailJob)
    end
  end
end
