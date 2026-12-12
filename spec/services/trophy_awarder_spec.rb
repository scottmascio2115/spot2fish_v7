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

    it 'does nothing, and asks nothing, without a species' do
      expect(count_queries { described_class.reevaluate_for(nil) }).to eq(0)
    end
  end
end
