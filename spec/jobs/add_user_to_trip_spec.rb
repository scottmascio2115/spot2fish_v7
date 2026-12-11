# frozen_string_literal: true

require 'rails_helper'

RSpec.describe AddUserToTrip, type: :job do
  before do
    allow(TripSummaryMailer).to receive(:summary_email).and_return(double(deliver_now: true))
  end
  describe '#perform' do
    context 'when user email is provided' do
      let!(:trip_email) { create(:trip_email, email: params[:user_email]) }
      let(:params) { { user_email: 'test@example.com' } }

      it 'creates the user since it is not found' do
        expect { AddUserToTrip.new.perform(params) }.to change(User, :count).by(1)
      end

      it 'associates the user with the trip' do
        AddUserToTrip.new.perform(params)
        user = User.find_by(email: params[:user_email])
        expect(trip_email.trip.users).to include(user)
      end

      it 'sends the invitee a trip-invite push deep-linking to the trip' do
        allow(PushNotifier).to receive(:notify)

        AddUserToTrip.new.perform(params)

        user = User.find_by(email: params[:user_email])
        trip = trip_email.trip
        expect(PushNotifier).to have_received(:notify)
          .with(user, title: 'Trip invite', body: "You've been added to #{trip.name}", url: "/trips/#{trip.id}")
      end
    end

    context 'when the invite names its trip' do
      let(:first_trip) { create(:trip) }
      let(:second_trip) { create(:trip) }

      before do
        create(:trip_email, trip: first_trip, email: 'pal@example.com')
        create(:trip_email, trip: second_trip, email: 'pal@example.com')
      end

      it 'adds a repeat invitee to the trip they were just invited to' do
        AddUserToTrip.new.perform({ trip_id: first_trip.id, user_email: 'pal@example.com' })
        AddUserToTrip.new.perform({ trip_id: second_trip.id, user_email: 'pal@example.com' })

        pal = User.find_by(email: 'pal@example.com')
        expect(first_trip.users).to contain_exactly(pal)
        expect(second_trip.users).to contain_exactly(pal)
      end

      it 'does not add the same member twice' do
        2.times { AddUserToTrip.new.perform({ trip_id: first_trip.id, user_email: 'pal@example.com' }) }

        expect(TripUser.where(trip_id: first_trip.id).count).to eq(1)
      end

      it 'ignores an address that was not invited to that trip' do
        other_trip = create(:trip)

        expect(AddUserToTrip.new.perform({ trip_id: other_trip.id, user_email: 'pal@example.com' })).to be(false)
        expect(other_trip.users).to be_empty
      end
    end

    context 'when the trip is not found' do
      let(:params) { { user_email: 'junk' } }

      it 'does not create a new user' do
        expect { AddUserToTrip.new.perform(params) }.not_to change(User, :count)
      end

      it 'does not send a push' do
        allow(PushNotifier).to receive(:notify)

        AddUserToTrip.new.perform(params)

        expect(PushNotifier).not_to have_received(:notify)
      end

      it 'does not associate the user with the trip' do
        AddUserToTrip.new.perform(params)
        expect(AddUserToTrip.new.perform(params)).to eql(false)
      end
    end
  end
end
