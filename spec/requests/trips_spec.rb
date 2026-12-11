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
      before { allow(TripSummaryKickoffJob).to receive(:perform_async) }

      it 'kicks off the invites once the invited emails are saved' do
        emails_at_kickoff = nil
        allow(TripSummaryKickoffJob).to receive(:perform_async) do |trip_id|
          emails_at_kickoff = TripEmail.where(trip_id: trip_id).pluck(:email)
        end

        post trips_path, params: { trip: base_attrs.merge(emails: 'a@example.com, b@example.com') }

        expect(emails_at_kickoff).to match_array(%w[a@example.com b@example.com])
      end

      it 'does not kick off invites for a trip without invited emails' do
        post trips_path, params: { trip: base_attrs }

        expect(TripSummaryKickoffJob).not_to have_received(:perform_async)
      end

      # The whole chain, run inline: create -> kickoff -> AddUserToTrip. The
      # summary mailer is stubbed here only because its call site is fixed
      # separately (see the AddUserToTrip spec for that fix).
      it 'adds each invited address to the new trip' do
        allow(TripSummaryMailer).to receive(:summary_email).and_return(double(deliver_now: true))
        allow(TripSummaryKickoffJob).to receive(:perform_async) { |trip_id| TripSummaryKickoffJob.new.perform(trip_id) }
        allow(AddUserToTrip).to receive(:perform_async) { |args| AddUserToTrip.new.perform(args) }

        post trips_path, params: { trip: base_attrs.merge(emails: 'pal@example.com') }

        trip = user.trips.last
        expect(trip.users.pluck(:email)).to match_array([user.email, 'pal@example.com'])
      end

      it 'creates a trip without spots or emails' do
        expect { post trips_path, params: { trip: base_attrs } }.to change(user.trips, :count).by(1)
        expect(response).to redirect_to(trips_path)
      end

      it 'adds valid participant emails' do
        post trips_path, params: { trip: base_attrs.merge(emails: 'a@example.com, b@example.com') }

        expect(user.trips.last.trip_emails.pluck(:email)).to match_array(%w[a@example.com b@example.com])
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
    end
  end
end
