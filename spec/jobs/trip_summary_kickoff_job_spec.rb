# frozen_string_literal: true

require 'rails_helper'

RSpec.describe TripSummaryKickoffJob, type: :job do
  describe '#perform' do
    it 'enqueues an AddUserToTrip job for each invited email' do
      trip = create(:trip)
      create(:trip_email, trip: trip, email: 'first@example.com')
      create(:trip_email, trip: trip, email: 'second@example.com')
      allow(AddUserToTrip).to receive(:perform_async)

      described_class.new.perform(trip.id)

      expect(AddUserToTrip).to have_received(:perform_async).with({ trip_id: trip.id, user_email: 'first@example.com' })
      expect(AddUserToTrip).to have_received(:perform_async).with({ trip_id: trip.id, user_email: 'second@example.com' })
    end

    it 'enqueues nothing when the trip has no invited emails' do
      trip = create(:trip)
      allow(AddUserToTrip).to receive(:perform_async)

      described_class.new.perform(trip.id)

      expect(AddUserToTrip).not_to have_received(:perform_async)
    end

    it 'raises when the trip does not exist' do
      expect { described_class.new.perform(-1) }.to raise_error(ActiveRecord::RecordNotFound)
    end
  end
end
