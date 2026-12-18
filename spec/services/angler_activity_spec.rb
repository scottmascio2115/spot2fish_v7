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

  # A bite report (S2F-089) on a spot the author does not own (the factory
  # would otherwise save one), so no save event comes with it.
  def post_bite_report(user, at:)
    create(:spot_report, user: user, spot: create(:spot, :public), created_at: at)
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

  # S2F-092: a bite report counts as activity, like a catch or a saved spot.
  it 'counts a bite report as an event at its created_at' do
    travel_to Time.zone.local(2026, 12, 9, 12) do
      reporter = create(:user)
      post_bite_report(reporter, at: 3.days.ago)
      catcher = create(:user)
      log_catch(catcher, at: 4.days.ago)

      events = described_class.events.pluck(:user_id, :created_at)
      expect(events).to contain_exactly([reporter.id, 3.days.ago], [catcher.id, 4.days.ago])

      latest = described_class.last_active_at_by_user.to_h { |row| [row.user_id, row.last_active_at] }
      expect(latest).to eq(reporter.id => 3.days.ago, catcher.id => 4.days.ago)
    end
  end

  it "leaves out smoke-test and official anglers' bite reports" do
    travel_to Time.zone.local(2026, 12, 9, 12) do
      [create(:user, :smoke_test), create(:user, :official), create(:user, :founder)].each do |excluded|
        post_bite_report(excluded, at: 1.day.ago)
      end

      expect(described_class.events.pluck(:user_id)).to be_empty
      expect(described_class.last_active_at_by_user.to_a).to be_empty
    end
  end

  describe '.last_active_at' do
    it 'last_active_at is the latest catch, save or bite report' do
      travel_to Time.zone.local(2026, 12, 9, 12) do
        angler = create(:user)
        log_catch(angler, at: 10.days.ago)
        save_spot(angler, at: 8.days.ago)
        post_bite_report(angler, at: 2.days.ago)
        expect(described_class.last_active_at(angler)).to eq(2.days.ago)

        log_catch(angler, at: 1.day.ago)
        expect(described_class.last_active_at(angler)).to eq(1.day.ago)

        reporter_only = create(:user)
        post_bite_report(reporter_only, at: 5.days.ago)
        expect(described_class.last_active_at(reporter_only)).to eq(5.days.ago)

        saver = create(:user)
        post_bite_report(saver, at: 6.days.ago)
        save_spot(saver, at: 4.days.ago)
        expect(described_class.last_active_at(saver)).to eq(4.days.ago)
      end
    end
  end

  # QA (S2F-092): a bite report hidden for review is still activity, as a reported catch is.
  it 'counts a bite report under review (QA)' do
    travel_to Time.zone.local(2026, 12, 9, 12) do
      reporter = create(:user)
      log_catch(reporter, at: 40.days.ago)
      report = post_bite_report(reporter, at: 2.days.ago)
      create(:report, reportable: report, user: create(:user))

      expect(described_class.events.where(user_id: reporter.id).pluck(:created_at))
        .to contain_exactly(40.days.ago, 2.days.ago)
      expect(described_class.last_active_at(reporter)).to eq(2.days.ago)
    end
  end
end
