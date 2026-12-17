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

  # Trip invites were switched off and their jobs and mailer deleted (S2F-071):
  # nothing about creating a trip can turn a typed address into an account.
  it 'creating a trip queues no job' do
    expect { create(:trip) }.not_to have_enqueued_job
  end

  it 'has no trip-invite switch, jobs or mailer' do
    %w[TripSummaryKickoffJob AddUserToTrip TripSummaryMailer].each do |name|
      expect(Object.const_defined?(name)).to be(false), "#{name} is still defined"
    end
    expect(Trip.const_defined?(:INVITES_ENABLED, false)).to be(false)
    # Rails adds an autosave after_create callback for every association; none is the app's own.
    own_after_create = Trip._create_callbacks.select { |callback| callback.kind == :after }
                           .reject { |callback| callback.filter.to_s.start_with?('autosave_associated_records_for_') }
    expect(own_after_create).to be_empty
  end
end
