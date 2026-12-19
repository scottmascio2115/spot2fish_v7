# frozen_string_literal: true

require 'rails_helper'

RSpec.describe User, 'smoke-test accounts', type: :model do
  describe 'scopes' do
    it 'partitions accounts via .real and .smoke_accounts' do
      real = create(:user)
      smoke = create(:user, :smoke_test)

      expect(User.real).to include(real)
      expect(User.real).not_to include(smoke)
      expect(User.smoke_accounts).to include(smoke)
      expect(User.smoke_accounts).not_to include(real)
    end
  end

  describe '#purge_smoke_content!' do
    it 'removes the smoke account content but leaves the account intact' do
      smoke = create(:user, :smoke_test)
      create(:spot, :public, users: [smoke])
      create(:post, user: smoke)

      counts = smoke.purge_smoke_content!

      expect(counts).to include(spots: 1, posts: 1)
      expect(smoke.reload.posts).to be_empty
      expect(smoke.spots).to be_empty
      expect(Spot.count).to eq(0) # destroyed, not just unlinked/orphaned
      expect(User.exists?(smoke.id)).to be(true)
    end

    it 'removes the bite reports the smoke account posted (S2F-090)' do
      smoke = create(:user, :smoke_test)
      create(:spot_report, user: smoke, spot: create(:spot, :public, users: [create(:user)]))
      real_report = create(:spot_report)

      counts = smoke.purge_smoke_content!

      expect(counts).to include(spot_reports: 1)
      expect(SpotReport.all).to contain_exactly(real_report)
    end

    it 'is a no-op for a non-smoke account' do
      real = create(:user)
      create(:post, user: real)

      expect { real.purge_smoke_content! }.not_to(change(Post, :count))
    end
  end
end
