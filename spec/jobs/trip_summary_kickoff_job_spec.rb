# frozen_string_literal: true

require 'rails_helper'

RSpec.describe TripSummaryKickoffJob, type: :job do
  describe '#perform' do
    it 'enqueues an AddUserToTrip job for each invited email' do
      trip = create(:trip)
      create(:trip_email, trip: trip, email: 'first@example.com')
      create(:trip_email, trip: trip, email: 'second@example.com')

      described_class.new.perform(trip.id)

      expect(AddUserToTrip).to have_been_enqueued.with({ user_email: 'first@example.com' })
      expect(AddUserToTrip).to have_been_enqueued.with({ user_email: 'second@example.com' })
    end

    it 'enqueues nothing when the trip has no invited emails' do
      trip = create(:trip)

      described_class.new.perform(trip.id)

      expect(AddUserToTrip).not_to have_been_enqueued
    end

    it 'hands each invite to AddUserToTrip intact through the queue' do
      trip = create(:trip)
      create(:trip_email, trip: trip, email: 'first@example.com')
      allow(TripSummaryMailer).to receive(:summary_email).and_return(double(deliver_now: true))

      perform_enqueued_jobs { described_class.perform_later(trip.id) }

      expect(trip.users.reload.map(&:email)).to eq(['first@example.com'])
    end

    it 'is dropped, not retried, when the trip was deleted before it ran' do
      expect { described_class.perform_now(-1) }.not_to raise_error
      expect(enqueued_jobs).to be_empty
    end

    it 'raises when the trip does not exist' do
      expect { described_class.new.perform(-1) }.to raise_error(ActiveRecord::RecordNotFound)
    end
  end
end
