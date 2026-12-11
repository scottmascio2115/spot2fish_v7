# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Trip, type: :model do
  describe '#deletable_by?' do
    let(:creator) { create(:user) }
    let(:member) { create(:user) }

    it 'is true only for the creator once a creator is recorded' do
      trip = create(:trip, users: [creator, member], creator: creator)

      expect(trip.deletable_by?(creator)).to be(true)
      expect(trip.deletable_by?(member)).to be(false)
      expect(trip.deletable_by?(create(:user))).to be(false)
      expect(trip.deletable_by?(nil)).to be(false)
    end

    it 'falls back to any member while the creator is unknown' do
      trip = create(:trip, users: [creator, member], creator: nil)

      expect(trip.deletable_by?(creator)).to be(true)
      expect(trip.deletable_by?(member)).to be(true)
      expect(trip.deletable_by?(create(:user))).to be(false)
    end

    it 'falls back to any member when the creator account is deleted' do
      trip = create(:trip, users: [creator, member], creator: creator)
      creator.destroy

      expect(trip.reload.creator_id).to be_nil
      expect(trip.deletable_by?(member)).to be(true)
    end
  end

  # describe 'callbacks' do
  #   it 'triggers TripSummaryKickoffJob with correct params after create' do
  #     trip = build(:trip)
  #     expect(TripSummaryKickoffJob).to receive(:perform_async).with(anything)
  #     trip.save
  #   end
  # end
end
