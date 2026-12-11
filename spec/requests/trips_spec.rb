# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Trips', type: :request do
  let(:user) { create(:user) }

  let(:base_attrs) do
    { name: 'Weekend Trip', start_date: '2026-07-01 08:00', end_date: '2026-07-02 17:00' }
  end

  describe 'authentication guard' do
    it 'redirects a guest to sign in' do
      get trips_path
      expect(response).to redirect_to(new_user_session_path)
    end
  end

  context 'when signed in' do
    before { sign_in user }

    describe 'GET /trips' do
      it 'lists the user trips' do
        create(:trip, users: [user], name: 'Keys Run')
        get trips_path

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('Keys Run')
      end
    end

    describe 'POST /trips' do
      it 'creates a trip without spots or emails' do
        expect { post trips_path, params: { trip: base_attrs } }.to change(user.trips, :count).by(1)
        expect(response).to redirect_to(trips_path)
      end

      it 'records the signed-in user as the creator' do
        post trips_path, params: { trip: base_attrs }

        expect(user.trips.last.creator).to eq(user)
      end

      it 'ignores a creator_id passed in the params' do
        other = create(:user)
        post trips_path, params: { trip: base_attrs.merge(creator_id: other.id) }

        expect(user.trips.last.creator).to eq(user)
      end

      it 'adds valid participant emails' do
        post trips_path, params: { trip: base_attrs.merge(emails: 'a@example.com, b@example.com') }

        expect(user.trips.last.trip_emails.pluck(:email)).to match_array(%w[a@example.com b@example.com])
      end

      # Trip invites are off. With a durable queue a kickoff job would run after
      # the invited emails are saved, i.e. it would start inviting people, so
      # creating a trip must not queue anything, whatever runs afterwards.
      it 'invites nobody: no job, account, membership, push or email for the listed addresses' do
        allow(PushNotifier).to receive(:notify)
        ActionMailer::Base.deliveries.clear

        perform_enqueued_jobs do
          post trips_path, params: { trip: base_attrs.merge(emails: 'a@example.com, b@example.com') }
        end

        trip = user.trips.last
        expect(trip.trip_emails.count).to eq(2)
        expect(enqueued_jobs + performed_jobs).to be_empty
        expect(trip.users).to contain_exactly(user)
        expect(User.where(email: %w[a@example.com b@example.com])).to be_empty
        expect(PushNotifier).not_to have_received(:notify)
        expect(ActionMailer::Base.deliveries).to be_empty
      end

      it 'skips all emails when any one is invalid' do
        post trips_path, params: { trip: base_attrs.merge(emails: 'a@example.com, not-an-email') }

        expect(user.trips.last.trip_emails).to be_empty
      end

      it 'attaches an existing spot' do
        spot = create(:spot, users: [user])
        post trips_path, params: { trip: base_attrs.merge(spots_attributes: { '0' => { id: spot.id } }) }

        expect(user.trips.last.spots).to include(spot)
      end

      it 'rejects a trip without a name' do
        post trips_path, params: { trip: base_attrs.merge(name: '') }
        expect(response).to have_http_status(:unprocessable_content)
      end
    end

    describe 'DELETE /trips/:id' do
      it 'destroys the trip' do
        trip = create(:trip, users: [user])
        expect { delete trip_path(trip) }.to change(Trip, :count).by(-1)
      end

      it 'destroys a trip that has invited emails' do
        trip = create(:trip, users: [user])
        create(:trip_email, trip: trip, email: 'pal@example.com')

        expect { delete trip_path(trip) }.to change(Trip, :count).by(-1)
        expect(TripEmail.where(trip_id: trip.id)).to be_empty
        expect(response).to redirect_to(trips_path)
      end

      context 'when the trip has a creator' do
        let(:creator) { create(:user) }
        let!(:trip) { create(:trip, users: [creator, user], creator: creator) }

        it 'lets the creator delete it' do
          sign_out user
          sign_in creator

          expect { delete trip_path(trip) }.to change(Trip, :count).by(-1)
          expect(response).to redirect_to(trips_path)
        end

        it 'refuses another member and keeps the trip' do
          expect { delete trip_path(trip) }.not_to change(Trip, :count)

          expect(response).to redirect_to(trip_path(trip))
          expect(flash[:alert]).to eq('Only the angler who created this trip can delete it.')
          expect(trip.reload.users).to contain_exactly(creator, user)
        end

        it 'refuses another member in place on a turbo_stream request' do
          expect { delete trip_path(trip), as: :turbo_stream }.not_to change(Trip, :count)

          expect(response).to have_http_status(:forbidden)
          expect(response.body).to include('Only the angler who created this trip can delete it.')
        end
      end

      it 'still lets any member delete a legacy trip with no creator' do
        trip = create(:trip, users: [create(:user), user], creator: nil)

        expect { delete trip_path(trip) }.to change(Trip, :count).by(-1)
      end

      it 'does not let a non-member delete a trip, with or without a creator' do
        owner = create(:user)
        create(:trip, users: [owner], creator: owner)
        create(:trip, users: [owner], creator: nil)

        Trip.find_each do |trip|
          expect { delete trip_path(trip) }.not_to change(Trip, :count)
          expect(response).to redirect_to(spots_path)
          expect(flash[:alert]).to eq('Record not found')
        end
      end
    end

    describe 'GET /trips/:id' do
      let(:creator) { create(:user) }

      it 'shows the delete button to the creator' do
        trip = create(:trip, users: [user], creator: user, name: 'Mine')
        get trip_path(trip)

        expect(response.body).to include('Delete Mine Trip')
      end

      it 'hides the delete button from a member who did not create the trip' do
        trip = create(:trip, users: [creator, user], creator: creator, name: 'Theirs')
        get trip_path(trip)

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('Theirs')
        expect(response.body).not_to include('Delete Theirs Trip')
      end

      it 'shows the delete button to any member of a legacy trip with no creator' do
        trip = create(:trip, users: [creator, user], creator: nil, name: 'Legacy')
        get trip_path(trip)

        expect(response.body).to include('Delete Legacy Trip')
      end
    end
  end
end
