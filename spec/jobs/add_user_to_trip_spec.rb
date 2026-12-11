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

      it 'does not add the user to the trip twice when the job runs again' do
        2.times { AddUserToTrip.new.perform(params) }

        user = User.find_by(email: params[:user_email])
        expect(TripUser.where(trip_id: trip_email.trip_id, user_id: user.id).count).to eq(1)
      end

      # Two copies of the job racing: each checks, sees no membership, and
      # inserts. The unique index turns the loser away; it must carry on.
      it 'carries on when a concurrent run adds the user between the check and the insert' do
        user = create(:user, email: params[:user_email])
        trip = trip_email.trip
        TripUser.insert_all!([{ trip_id: trip.id, user_id: user.id }])
        allow_any_instance_of(ActiveRecord::Associations::CollectionProxy).to receive(:exists?).and_return(false)

        expect { AddUserToTrip.new.perform(params) }.not_to raise_error

        expect(TripUser.where(trip_id: trip.id, user_id: user.id).count).to eq(1)
        expect(TripSummaryMailer).to have_received(:summary_email)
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

    # Blocking bars interaction between the pair; a trip invite is one more way
    # to reach (and push-notify) someone who has blocked you.
    context 'when the invitee and a trip member have a block between them' do
      let(:organizer) { create(:user) }
      let(:invitee) { create(:user) }
      let(:trip) { create(:trip, users: [organizer], name: 'Come fish with me') }
      let(:params) { { user_email: invitee.email } }

      before do
        create(:trip_email, trip: trip, email: invitee.email)
        allow(PushNotifier).to receive(:notify)
      end

      it 'does not add an angler who blocked the organizer, or notify them' do
        invitee.block(organizer)

        expect(AddUserToTrip.new.perform(params)).to be(false)

        expect(trip.reload.users).to contain_exactly(organizer)
        expect(PushNotifier).not_to have_received(:notify)
        expect(TripSummaryMailer).not_to have_received(:summary_email)
      end

      it 'does not add an angler the organizer has blocked' do
        organizer.block(invitee)

        AddUserToTrip.new.perform(params)

        expect(trip.reload.users).to contain_exactly(organizer)
      end

      it 'adds them as usual once the block is lifted' do
        invitee.block(organizer)
        invitee.unblock(organizer)

        AddUserToTrip.new.perform(params)

        expect(trip.reload.users).to contain_exactly(organizer, invitee)
        expect(PushNotifier).to have_received(:notify)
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
