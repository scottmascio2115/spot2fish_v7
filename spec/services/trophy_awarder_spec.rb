# frozen_string_literal: true

require 'rails_helper'

RSpec.describe TrophyAwarder do
  include ActiveSupport::Testing::TimeHelpers

  let(:fish) { create(:fish) }

  # Build a catch for `fish` directly via the awarder's eligibility surface.
  # `with_photo` controls trophy eligibility; the after_commit hook on Catch also
  # runs the awarder, so creating an eligible catch already awards it. Catches
  # are public unless a spec says otherwise: only public catches are eligible.
  def catch_for(length: nil, weight: nil, photo: true, created_at: 1.day.ago, public: true)
    traits = photo ? [:with_photo] : []
    create(:catch, *traits, fish: fish, length: length, weight: weight, created_at: created_at, public: public)
  end

  def holder(category = :length)
    Trophy.find_by(fish: fish, category: category)&.catch
  end

  describe 'visibility: only public catches are eligible' do
    it 'never awards a trophy to a private catch' do
      catch_for(length: 30, weight: 12, public: false)

      described_class.reevaluate_for(fish.id)

      expect(Trophy.where(fish: fish)).to be_empty
    end

    it 'is private by default, so a catch logged without sharing wins nothing' do
      create(:catch, :with_photo, fish: fish, length: 30, weight: 12)

      expect(Trophy.where(fish: fish)).to be_empty
    end

    it 'passes over a bigger private catch for a smaller public one' do
      catch_for(length: 40, public: false)
      shared = catch_for(length: 20)

      expect(holder).to eq(shared)
    end

    it 're-awards to the next public catch when the holder is made private' do
      winner = catch_for(length: 30)
      runner_up = catch_for(length: 22)
      expect(holder).to eq(winner)

      winner.update!(public: false)

      expect(holder).to eq(runner_up)
    end

    it 'removes both trophies when the only holder is made private' do
      only = catch_for(length: 30, weight: 12)
      expect(Trophy.where(fish: fish).count).to eq(2)

      only.update!(public: false)

      expect(Trophy.where(fish: fish)).to be_empty
    end

    it 'awards a private catch the moment it is made public' do
      catch_for(length: 22)
      hidden = catch_for(length: 30, public: false)

      hidden.update!(public: true)

      expect(holder).to eq(hidden)
    end

    it 'skips a private runner-up when the holder is destroyed' do
      winner = catch_for(length: 30)
      catch_for(length: 26, public: false)
      third = catch_for(length: 22)

      winner.destroy

      expect(holder).to eq(third)
    end
  end

  # A catch with a pending report (a member's, or the one photo moderation
  # files) is hidden everywhere, its trophy card included. It must not sit on
  # the record meanwhile: the next eligible catch holds it until the review is
  # over.
  describe 'moderation: a catch under review is not eligible' do
    let!(:winner) { catch_for(length: 30, weight: 12) }

    def trophy_row(category = :length)
      Trophy.find_by(fish: fish, category: category)
    end

    it 'passes both trophies to the next eligible public catch when the holder is reported' do
      runner_up = catch_for(length: 22, weight: 9)

      create(:report, reportable: winner)

      expect(holder(:length)).to eq(runner_up)
      expect(holder(:weight)).to eq(runner_up)
    end

    # Deleting the row would delete its likes and comments, which any member
    # could then do to any record by reporting the catch.
    it 'parks the trophy, hidden, with its likes and comments when no other catch can take it' do
      catch_for(length: 40, weight: 20, public: false)
      row = trophy_row
      create(:like, likeable: row)
      create(:comment, commentable: row)

      create(:report, reportable: winner)

      expect(trophy_row).to eq(row)
      expect(holder).to eq(winner)
      expect(Trophy.visible.where(fish: fish)).to be_empty
      expect([row.likes.count, row.comments.count]).to eq([1, 1])
    end

    # The parked holder is found through the trophy row's catch_id. Rows here
    # are numbered far from any catch, so looking it up by the row's own id
    # (or anything but catch_id) finds nobody and the row would be dropped.
    it 'finds the parked holder by the trophy row\'s catch, not by the row\'s own id' do
      Trophy.where(fish: fish).delete_all
      ActiveRecord::Base.connection.execute(
        "SELECT setval(pg_get_serial_sequence('trophies', 'id'), (SELECT COALESCE(MAX(id), 0) FROM trophies) + 100000)"
      )
      described_class.reevaluate_for(fish.id)
      row = trophy_row
      expect(row.id).not_to eq(winner.id)

      create(:report, reportable: winner)

      expect(trophy_row).to eq(row)
      expect(holder).to eq(winner)
    end

    it 'moves a parked trophy to the first catch that can take it' do
      create(:report, reportable: winner)

      newcomer = catch_for(length: 5)

      expect(holder).to eq(newcomer)
    end

    it 'removes a parked trophy for good when its catch is made private' do
      create(:report, reportable: winner)

      winner.update!(public: false)
      expect(Trophy.where(fish: fish)).to be_empty

      winner.update!(public: true)
      expect(Trophy.where(fish: fish)).to be_empty
    end

    it 'never awards a catch that is under review, however often it is re-evaluated' do
      create(:report, reportable: winner)
      runner_up = catch_for(length: 10)

      3.times { described_class.reevaluate_for(fish.id) }

      expect(holder).to eq(runner_up)
    end

    it 'gives the trophy back when the report is dismissed' do
      runner_up = catch_for(length: 22)
      report = create(:report, reportable: winner)
      expect(holder).to eq(runner_up)

      report.dismissed!

      expect(holder).to eq(winner)
    end

    it 'gives the trophy back when the report is withdrawn (its reporter deletes their account)' do
      reporter = create(:user)
      runner_up = catch_for(length: 22)
      create(:report, reportable: winner, user: reporter)
      expect(holder).to eq(runner_up)

      reporter.destroy!

      expect(holder).to eq(winner)
    end

    it 'stays ineligible while any one of several reports is still pending' do
      runner_up = catch_for(length: 22)
      first = create(:report, reportable: winner)
      create(:report, reportable: winner)

      first.dismissed!

      expect(holder).to eq(runner_up)
    end

    it 'keeps an admin revocation: clearing a review never brings a revoked trophy back' do
      report = create(:report, reportable: winner)
      winner.update_column(:trophy_revoked_at, Time.current)

      report.dismissed!

      expect(Trophy.where(fish: fish)).to be_empty
    end

    it 'does not make a private catch eligible when its review clears' do
      winner.update!(public: false)
      report = create(:report, reportable: winner)

      report.dismissed!

      expect(Trophy.where(fish: fish)).to be_empty
    end

    it 'leaves the current holder and its trophy row alone when a catch under review is deleted' do
      runner_up = catch_for(length: 22)
      create(:report, reportable: winner)
      row = trophy_row

      winner.destroy!

      expect(trophy_row).to eq(row)
      expect(holder).to eq(runner_up)
    end

    it 'ignores reports on anything that is not a catch' do
      create(:report, reportable: create(:post))
      create(:report, reportable: trophy_row)

      expect(holder).to eq(winner)
    end
  end

  describe 'eligibility (DESIGN DECISION 2)' do
    it 'never awards a catch whose trophy a moderator revoked' do
      revoked = catch_for(length: 40)
      revoked.update_column(:trophy_revoked_at, Time.current)
      runner_up = catch_for(length: 30)

      described_class.reevaluate_for(fish.id)

      expect(Trophy.find_by(fish: fish, category: :length).catch).to eq(runner_up)
    end

    it 'never awards a length trophy to a photo-less catch' do
      catch_for(length: 30, photo: false)

      described_class.reevaluate_for(fish.id)

      expect(Trophy.find_by(fish: fish, category: :length)).to be_nil
    end

    it 'never awards a weight trophy to a photo-less catch' do
      catch_for(weight: 12, photo: false)

      described_class.reevaluate_for(fish.id)

      expect(Trophy.find_by(fish: fish, category: :weight)).to be_nil
    end

    it 'awards length only to a catch that has both a photo and a length' do
      no_length = catch_for(weight: 5, length: nil)

      expect(Trophy.find_by(fish: fish, category: :length)).to be_nil
      expect(no_length.length).to be_nil
    end
  end

  describe 'awarding the record holder' do
    it 'awards the longest eligible catch the length trophy' do
      catch_for(length: 18)
      longest = catch_for(length: 24)

      trophy = Trophy.find_by(fish: fish, category: :length)
      expect(trophy.catch).to eq(longest)
      expect(trophy.value).to eq(24)
    end

    it 'awards the heaviest eligible catch the weight trophy' do
      catch_for(weight: 6)
      heaviest = catch_for(weight: 9)

      trophy = Trophy.find_by(fish: fish, category: :weight)
      expect(trophy.catch).to eq(heaviest)
    end

    it 'keeps length and weight independent — different catches may hold each' do
      long_one  = catch_for(length: 30, weight: 2)
      heavy_one = catch_for(length: 10, weight: 20)

      expect(Trophy.find_by(fish: fish, category: :length).catch).to eq(long_one)
      expect(Trophy.find_by(fish: fish, category: :weight).catch).to eq(heavy_one)
    end
  end

  describe 'tiebreak (DESIGN DECISION 4)' do
    it 'gives a tie to the earliest created_at' do
      earlier = catch_for(length: 20, created_at: 3.days.ago)
      catch_for(length: 20, created_at: 1.day.ago)

      expect(Trophy.find_by(fish: fish, category: :length).catch).to eq(earlier)
    end
  end

  describe 'displacing the prior holder (DESIGN DECISION 5)' do
    it 'moves the trophy to a new record-setting catch' do
      old_holder = catch_for(length: 20)
      expect(Trophy.find_by(fish: fish, category: :length).catch).to eq(old_holder)

      new_holder = catch_for(length: 28)
      expect(Trophy.find_by(fish: fish, category: :length).catch).to eq(new_holder)
    end
  end

  describe 'handing a displaced holder to TrophyBeatenNotice' do
    before do
      freeze_time
      allow(TrophyBeatenNotice).to receive(:consider)
    end

    it 'passes the catch that held the row before, not the trophy' do
      old_holder = catch_for(length: 20)
      new_holder = catch_for(length: 28)

      expect(TrophyBeatenNotice).to have_received(:consider).once.with(
        trophy: Trophy.find_by(fish: fish, category: :length),
        previous_catch: old_holder,
        trigger: new_holder
      )
    end

    it 'does not consider a notice when the row is created from nothing' do
      catch_for(length: 20, weight: 5)

      expect(TrophyBeatenNotice).not_to have_received(:consider)
    end
  end

  describe 'idempotency' do
    it 'yields the same holder no matter how many times it runs' do
      winner = catch_for(length: 25)
      catch_for(length: 15)

      3.times { described_class.reevaluate_for(fish.id) }

      trophies = Trophy.where(fish: fish, category: :length)
      expect(trophies.count).to eq(1)
      expect(trophies.first.catch).to eq(winner)
    end

    it 'does not rewrite the trophy row when the holder is unchanged' do
      catch_for(length: 25)
      trophy = Trophy.find_by(fish: fish, category: :length)
      original_updated_at = trophy.updated_at

      travel_to(1.hour.from_now) { described_class.reevaluate_for(fish.id) }

      expect(trophy.reload.updated_at).to eq(original_updated_at)
    end
  end

  describe 'clearing a trophy' do
    it 'removes the trophy when its last eligible catch is destroyed' do
      only = catch_for(length: 25)
      expect(Trophy.find_by(fish: fish, category: :length)).to be_present

      only.destroy

      expect(Trophy.find_by(fish: fish, category: :length)).to be_nil
    end

    it 'falls back to the next-best catch when the holder is destroyed' do
      winner = catch_for(length: 30)
      runner_up = catch_for(length: 22)
      expect(Trophy.find_by(fish: fish, category: :length).catch).to eq(winner)

      winner.destroy

      expect(Trophy.find_by(fish: fish, category: :length).catch).to eq(runner_up)
    end
  end

  describe '.reevaluate_for' do
    include QueryCounter

    it 'takes a catch and re-awards the species of that catch, not the catch id' do
      catch = create(:catch, :public, :with_photo, id: fish.id + 30_000, fish: fish, length: 12)
      Trophy.delete_all

      described_class.reevaluate_for(catch)

      expect(holder).to eq(catch)
    end

    it 'never lets a bigger catch of another species take this species\' record' do
      mine = catch_for(length: 12)
      create(:catch, :public, :with_photo, fish: create(:fish), length: 99)

      described_class.reevaluate_for(fish.id)

      expect(holder).to eq(mine)
    end

    it 'does nothing, and asks nothing, without a species' do
      expect(count_queries { described_class.reevaluate_for(nil) }).to eq(0)
    end
  end
end
