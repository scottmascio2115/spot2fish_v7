# frozen_string_literal: true

require 'rails_helper'

# A bite report: how a spot fished, in one of four words, with an optional
# short note and ice thickness. Crew-only for a week (S2F-089).
RSpec.describe SpotReport, type: :model do
  include ActiveSupport::Testing::TimeHelpers

  around { |example| travel_to(Time.zone.local(2026, 12, 17, 15, 0, 0)) { example.run } }

  let(:author) { create(:user) }
  let(:spot) { create(:spot, :public, users: [author]) }

  def report_by(user = author, at: nil, on: spot, **attrs)
    report = create(:spot_report, user:, spot: on, **attrs)
    report.update_columns(created_at: at, updated_at: at) if at
    report
  end

  describe 'validations' do
    it 'requires one of the four bites' do
      expect(SpotReport.bites).to eq('none' => 0, 'slow' => 1, 'good' => 2, 'hot' => 3)
      %w[none slow good hot].each do |bite|
        expect(build(:spot_report, user: author, spot:, bite:)).to be_valid
      end

      missing = build(:spot_report, user: author, spot:, bite: nil)
      expect(missing).not_to be_valid
      expect(missing.errors[:bite]).to be_present

      unknown = build(:spot_report, user: author, spot:, bite: 'epic')
      expect(unknown).not_to be_valid
      expect(unknown.errors[:bite]).to be_present
    end

    it 'labels every bite, with "none" reading as a real result' do
      expect(SpotReport::BITE_LABELS).to eq('none' => 'Skunked (no bites)', 'slow' => 'Slow',
                                            'good' => 'Good', 'hot' => 'Hot')
      expect(SpotReport::BITE_LABELS.keys).to eq(SpotReport.bites.keys)
    end

    it 'squishes the note and refuses 141 characters' do
      report = build(:spot_report, user: author, spot:, note: "  slow   on\n top,  \t fish deep  ")
      expect(report).to be_valid
      expect(report.note).to eq('slow on top, fish deep')

      expect(build(:spot_report, user: author, spot:, note: " \n ").tap(&:validate).note).to be_nil
      expect(build(:spot_report, user: author, spot:, note: nil)).to be_valid

      expect(build(:spot_report, user: author, spot:, note: 'a' * 140)).to be_valid
      too_long = build(:spot_report, user: author, spot:, note: 'a' * 141)
      expect(too_long).not_to be_valid
      expect(too_long.errors[:note]).to be_present
    end

    it 'counts the note after squishing' do
      expect(build(:spot_report, user: author, spot:, note: "#{'a' * 140}   ")).to be_valid
    end

    it 'accepts 0.5 to 60 inches with one decimal and refuses 0, 60.5 and 4.25' do
      [nil, '', 0.5, '6.5', 60, '60.0', 12].each do |ice|
        report = build(:spot_report, user: author, spot:, ice_thickness_in: ice)
        expect(report).to be_valid, "#{ice.inspect} should be accepted: #{report.errors.full_messages}"
      end

      [0, '0', -1, 60.5, 61, 4.25, '4.25', '60.04', '0.05', 'thick'].each do |ice|
        report = build(:spot_report, user: author, spot:, ice_thickness_in: ice)
        expect(report).not_to be_valid, "#{ice.inspect} should be refused"
        expect(report.errors[:ice_thickness_in]).to be_present
      end
    end

    it 'stores the ice thickness it was given' do
      expect(report_by(ice_thickness_in: '6.5').reload.ice_thickness_in).to eq(BigDecimal('6.5'))
    end

    it 'refuses a spot the angler cannot view' do
      private_spot = create(:spot, users: [create(:user)], visibility: :private_spot)
      report = build(:spot_report, user: author, spot: private_spot)

      expect(report).not_to be_valid
      expect(report.errors[:spot]).to be_present

      shared = create(:spot, :shared, users: [create(:user)])
      create(:spot_share, spot: shared, user: author)
      expect(build(:spot_report, user: author, spot: shared)).to be_valid
      expect(build(:spot_report, user: author, spot: create(:spot, :public, users: [create(:user)]))).to be_valid
    end

    it 'requires a spot and an author' do
      expect(build(:spot_report, user: author, spot: nil)).not_to be_valid

      # With no author there is nobody to check the spot against: the only
      # complaint is the missing author.
      private_spot = create(:spot, users: [create(:user)], visibility: :private_spot)
      authorless = build(:spot_report, user: nil, spot: private_spot)
      expect(authorless).not_to be_valid
      expect(authorless.errors[:user]).to be_present
      expect(authorless.errors[:spot]).to be_empty
    end

    it 'refuses a second report on the same spot within 6 hours' do
      report_by(at: 5.hours.ago - 59.minutes)

      again = build(:spot_report, user: author, spot:)
      expect(again).not_to be_valid
      expect(again.errors.full_messages).to include('You reported this spot in the last 6 hours')
    end

    it 'allows the next report on that spot once 6 hours have passed' do
      report_by(at: 6.hours.ago - 1.second)

      expect(build(:spot_report, user: author, spot:)).to be_valid
    end

    it 'counts only the same angler on the same spot toward the 6 hours' do
      report_by(at: 1.hour.ago)
      other_spot = create(:spot, :public, users: [author])
      crew = create(:user)

      expect(build(:spot_report, user: author, spot: other_spot)).to be_valid
      expect(build(:spot_report, user: crew, spot:)).to be_valid
    end

    it 'refuses the 21st report in a day' do
      spots = create_list(:spot, 21, :public, users: [author])
      spots.first(20).each_with_index { |s, i| report_by(on: s, at: (23.hours + 50.minutes).ago + i.minutes) }

      last = build(:spot_report, user: author, spot: spots.last)
      expect(last).not_to be_valid
      expect(last.errors.full_messages).to include("You've posted 20 bite reports today")
    end

    it 'allows the 20th report in a day, and another once the oldest is a day old' do
      spots = create_list(:spot, 21, :public, users: [author])
      report_by(on: spots[0], at: 1.day.ago - 1.second)
      spots[1..18].each { |s| report_by(on: s, at: 2.hours.ago) }

      expect(build(:spot_report, user: author, spot: spots[19])).to be_valid
      report_by(on: spots[19])
      expect(build(:spot_report, user: author, spot: spots[20])).to be_valid
      expect(SpotReport.where(user: author).count).to eq(20)
    end

    it "counts only the angler's own reports toward the day" do
      other = create(:user)
      create_list(:spot, 20, :public, users: [other]).each { |s| report_by(other, on: s) }

      expect(build(:spot_report, user: author, spot:)).to be_valid
    end

    it 'checks the limits only when a report is created' do
      report = report_by
      report_by(on: create(:spot, :public, users: [author]))

      report.note = 'Edited'
      expect(report).to be_valid
    end
  end

  describe 'who sees a report' do
    let(:owner) { create(:user) }
    let(:co_owner) { create(:user) }
    let(:reporter) { create(:user) }
    let(:public_spot) { create(:spot, :public, users: [owner, co_owner]) }
    let(:follower) { create(:user).tap { |u| u.follow(reporter) } }
    let(:stranger) { create(:user) }

    def bite_report(by: reporter, on: public_spot, at: 1.hour.ago, **attrs)
      report_by(by, on:, at:, **attrs)
    end

    it 'the author always sees their own' do
      report = bite_report(at: 30.days.ago)
      create(:report, reportable: report)
      reporter.update!(smoke_test: true)

      expect(report.viewable_by?(reporter)).to be(true)
    end

    it 'an owner and a co-owner see a stranger\'s report on their public spot' do
      report = bite_report

      expect(report.viewable_by?(owner)).to be(true)
      expect(report.viewable_by?(co_owner)).to be(true)
      expect(described_class.crew_recent(public_spot, owner)).to eq([report])
      expect(described_class.crew_recent(public_spot, co_owner)).to eq([report])
    end

    it 'an owner sees reports on their private spot from anglers it is shared with' do
      private_spot = create(:spot, :shared, users: [owner])
      create(:spot_share, spot: private_spot, user: reporter)
      report = bite_report(on: private_spot)

      expect(report.viewable_by?(owner)).to be(true)
      expect(described_class.crew_recent(private_spot, owner)).to eq([report])
    end

    it 'a follower of the reporter sees it' do
      report = bite_report

      expect(report.viewable_by?(follower)).to be(true)
      expect(described_class.crew_recent(public_spot, follower)).to eq([report])
    end

    it 'a stranger never does' do
      report = bite_report
      reporter.follow(stranger) # following the stranger back is not the same

      expect(report.viewable_by?(stranger)).to be(false)
      expect(described_class.crew_recent(public_spot, stranger)).to be_empty
      expect(report.viewable_by?(nil)).to be(false)
      expect(described_class.crew_recent(public_spot, nil)).to be_empty
    end

    it 'a follower who cannot view the spot sees nothing' do
      spot = create(:spot, :shared, users: [owner])
      create(:spot_share, spot:, user: reporter)
      report = bite_report(on: spot)
      spot.spot_shares.destroy_all
      spot.update!(visibility: :private_spot)

      expect(report.viewable_by?(follower)).to be(false)
      expect(described_class.crew_recent(spot, follower)).to be_empty
    end

    it 'drops reports older than 7 days' do
      fresh = bite_report(at: 7.days.ago + 1.minute)
      stale = bite_report(by: create(:user).tap { |u| follower.follow(u) }, at: 7.days.ago - 1.minute)

      expect(fresh.viewable_by?(follower)).to be(true)
      fresh.update_columns(created_at: 7.days.ago)
      expect(fresh.viewable_by?(follower)).to be(true)
      expect(described_class.crew_recent(public_spot, owner)).to eq([fresh])
      expect(stale.viewable_by?(follower)).to be(false)
      expect(stale.viewable_by?(owner)).to be(false)
      expect(described_class.crew_recent(public_spot, owner)).to eq([fresh])
    end

    it 'hides a report under review from everyone but its author' do
      report = bite_report
      create(:report, reportable: report)

      expect(report.viewable_by?(reporter)).to be(true)
      expect(report.viewable_by?(follower)).to be(false)
      expect(report.viewable_by?(owner)).to be(false)
      expect(described_class.crew_recent(public_spot, owner)).to be_empty

      report.reports.update_all(status: Report.statuses[:dismissed])
      expect(report.viewable_by?(owner)).to be(true)
      expect(described_class.crew_recent(public_spot, owner)).to eq([report])
    end

    it 'hides it when either angler blocked the other' do
      report = bite_report

      expect(report.viewable_by?(owner)).to be(true)
      expect(report.viewable_by?(co_owner)).to be(true)

      # Owners see it through the spot, not a follow, so only the block hides it.
      owner.block(reporter)
      expect(report.viewable_by?(User.find(owner.id))).to be(false)
      expect(described_class.crew_recent(public_spot, User.find(owner.id))).to be_empty

      reporter.block(co_owner)
      expect(report.viewable_by?(User.find(co_owner.id))).to be(false)
      expect(described_class.crew_recent(public_spot, User.find(co_owner.id))).to be_empty

      blocking_follower = User.find(follower.id)
      blocking_follower.block(reporter)
      expect(report.viewable_by?(User.find(follower.id))).to be(false)
    end

    it 'hides smoke-test reporters' do
      report = bite_report
      reporter.update!(smoke_test: true)

      expect(report.reload.viewable_by?(owner)).to be(false)
      expect(report.viewable_by?(follower)).to be(false)
      expect(described_class.crew_recent(public_spot, owner)).to be_empty
      expect(described_class.crew_recent(public_spot, follower)).to be_empty
    end

    it 'returns at most 3, newest first, without the viewer\'s own' do
      anglers = create_list(:user, 4)
      oldest = bite_report(by: anglers[0], at: 4.hours.ago)
      newest = bite_report(by: anglers[1], at: 10.minutes.ago)
      middle = bite_report(by: anglers[2], at: 2.hours.ago)
      second = bite_report(by: anglers[3], at: 1.hour.ago)
      bite_report(by: owner, at: 1.minute.ago)

      crew = described_class.crew_recent(public_spot, owner)
      expect(crew.to_a).to eq([newest, second, middle])
      expect(crew).not_to include(oldest)
      expect(described_class::CREW_LIMIT).to eq(3)
    end

    it 'only returns reports at that spot' do
      other_spot = create(:spot, :public, users: [owner])
      here = bite_report
      bite_report(by: create(:user), on: other_spot)

      expect(described_class.crew_recent(public_spot, owner)).to eq([here])
    end

    it 'loads the reporters with the reports, in a fixed number of queries' do
      create_list(:user, 2).each { |angler| bite_report(by: angler) }

      reports = described_class.crew_recent(public_spot, owner).to_a
      expect(reports.map { |report| report.association(:user).loaded? }).to eq([true, true])
    end

    it 'gives admins no extra visibility' do
      report = bite_report
      admin = create(:user, :admin)

      expect(report.viewable_by?(admin)).to be(false)
      expect(described_class.crew_recent(public_spot, admin)).to be_empty
    end
  end

  # QA (S2F-089): cases the developer's examples did not separate.
  describe 'who sees a report: QA edge cases' do
    let(:owner) { create(:user) }
    let(:public_spot) { create(:spot, :public, users: [owner]) }
    let(:followed) { create(:user) }
    let(:unfollowed) { create(:user) }
    let(:follower) { create(:user).tap { |u| u.follow(followed) } }

    def bite_report(by:, on: public_spot, at: 1.hour.ago)
      report_by(by, on:, at:)
    end

    it 'a follower who does not own the spot gets only the anglers they follow' do
      mine = bite_report(by: followed)
      others = bite_report(by: unfollowed, at: 10.minutes.ago)

      expect(described_class.crew_recent(public_spot, follower)).to eq([mine])
      expect(others.viewable_by?(follower)).to be(false)
      # The owner gets both, newest first.
      expect(described_class.crew_recent(public_spot, owner)).to eq([others, mine])
    end

    it 'a follower the reporter has blocked sees nothing, by record or by list' do
      report = bite_report(by: followed)
      followed.block(follower)
      viewer = User.find(follower.id)

      expect(report.viewable_by?(viewer)).to be(false)
      expect(described_class.crew_recent(public_spot, viewer)).to be_empty
    end

    it 'the author still sees their own after losing access to the spot' do
      shared = create(:spot, :shared, users: [owner])
      create(:spot_share, spot: shared, user: followed)
      report = bite_report(by: followed, on: shared)
      shared.spot_shares.destroy_all
      shared.update!(visibility: :private_spot)

      expect(report.reload.viewable_by?(followed)).to be(true)
      expect(described_class.crew_recent(shared, followed)).to be_empty
    end

    it 'reported bite reports do not count toward posting suspension' do
      spots = create_list(:spot, User::POSTING_SUSPENSION_THRESHOLD, :public, users: [followed])
      spots.each { |s| create(:report, reportable: bite_report(by: followed, on: s)) }

      expect(followed.reload.posting_suspended?).to be(false)
    end
  end

  describe 'deletion' do
    it 'is destroyed with its spot and with its author' do
      on_spot = report_by
      create(:report, reportable: on_spot)
      by_author = report_by(on: create(:spot, :public, users: [create(:user)]))
      create(:report, reportable: by_author)

      expect { spot.destroy! }.to change(described_class, :count).by(-1).and change(Report, :count).by(-1)
      expect { author.reload.destroy! }.to change(described_class, :count).by(-1).and change(Report, :count).by(-1)
      expect(described_class.exists?(by_author.id)).to be(false)
    end

    it 'goes with a deleted spot or angler even when callbacks are skipped (database cascade)' do
      first = report_by
      UserSpot.where(spot_id: spot.id).delete_all
      Spot.where(id: spot.id).delete_all
      expect(described_class.exists?(first.id)).to be(false)

      other = create(:user)
      second = report_by(other, on: create(:spot, :public, users: [other]))
      UserSpot.where(user_id: other.id).delete_all
      User.where(id: other.id).delete_all
      expect(described_class.exists?(second.id)).to be(false)
    end
  end
end
