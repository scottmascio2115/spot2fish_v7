# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ThrottleLog, type: :model do
  describe 'columns' do
    it 'can be created for a guest (nil user_id)' do
      log = ThrottleLog.create!(ip: '1.2.3.4', path: '/ai/fishing_guide',
                                request_method: 'POST', timestamp: Time.current)
      expect(log.user_id).to be_nil
    end

    it 'can be created for a signed-in user (user_id set)' do
      user = create(:user)
      log = ThrottleLog.create!(user_id: user.id, ip: '1.2.3.4', path: '/ai/fishing_guide',
                                request_method: 'POST', timestamp: Time.current)
      expect(log.user_id).to eq(user.id)
    end
  end

  describe '.prune!' do
    it 'deletes rows older than the default cutoff (31 days) and keeps the 30-day chart window' do
      old = create(:throttle_log, timestamp: 32.days.ago)
      recent = create(:throttle_log, timestamp: 30.days.ago)

      ThrottleLog.prune!

      expect(ThrottleLog.exists?(old.id)).to be(false)
      expect(ThrottleLog.exists?(recent.id)).to be(true)
    end

    it 'honors an explicit older_than: cutoff' do
      stale = create(:throttle_log, timestamp: 2.hours.ago)
      fresh = create(:throttle_log, timestamp: 10.minutes.ago)

      ThrottleLog.prune!(older_than: 1.hour.ago)

      expect(ThrottleLog.exists?(stale.id)).to be(false)
      expect(ThrottleLog.exists?(fresh.id)).to be(true)
    end
  end
end
