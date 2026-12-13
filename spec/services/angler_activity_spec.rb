# frozen_string_literal: true

require 'rails_helper'

RSpec.describe AnglerActivity do
  include ActiveSupport::Testing::TimeHelpers

  def log_catch(user, at:)
    create(:catch, :spotless, user: user, created_at: at)
  end

  def save_spot(user, at:)
    UserSpot.create!(user: user, spot: create(:spot), created_at: at)
  end

  it 'events and last_active_at_by_user cover only real, non-official anglers' do
    travel_to Time.zone.local(2026, 12, 9, 12) do
      angler = create(:user)
      log_catch(angler, at: 5.days.ago)
      save_spot(angler, at: 2.days.ago)

      [create(:user, :smoke_test), create(:user, :official), create(:user, :founder)].each do |excluded|
        log_catch(excluded, at: 1.day.ago)
        save_spot(excluded, at: 1.day.ago)
      end

      events = described_class.events.pluck(:user_id, :created_at)
      expect(events).to contain_exactly([angler.id, 5.days.ago], [angler.id, 2.days.ago])

      latest = described_class.last_active_at_by_user.to_h { |row| [row.user_id, row.last_active_at] }
      expect(latest).to eq(angler.id => 2.days.ago)
    end
  end

  it 'counts a save of a spot that was later soft-deleted' do
    travel_to Time.zone.local(2026, 12, 9, 12) do
      angler = create(:user)
      UserSpot.create!(user: angler, spot: create(:spot, deleted_at: 1.hour.ago), created_at: 3.days.ago)

      expect(described_class.events.pluck(:user_id)).to eq([angler.id])
    end
  end
end
