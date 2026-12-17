# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Trips', type: :request do
  let(:user) { create(:user) }

  let(:base_attrs) do
    { name: 'Weekend Trip', start_date: '2026-07-01 08:00', end_date: '2026-07-02 17:00' }
  end

  # Stubs the flag off for this card only; every other flag keeps its test default.
  def stub_trip_form_without_emails(enabled)
    allow(FeatureFlag).to receive(:enabled?).and_call_original
    allow(FeatureFlag).to receive(:enabled?).with(:trip_form_without_emails, anything).and_return(enabled)
  end

  describe 'authentication guard' do
    it 'redirects a guest to sign in' do
      get trips_path
      expect(response).to redirect_to(new_user_session_path)
    end

    it 'redirects a guest posting a trip to sign in, creating nothing' do
      expect { post trips_path, params: { trip: base_attrs.merge(emails: 'a@example.com') } }
        .not_to change(Trip, :count)
      expect(response).to redirect_to(new_user_session_path)
      expect(TripEmail.count).to eq(0)
    end

    it 'new sends a user without terms to the EULA page' do
      not_agreed = create(:user)
      not_agreed.update_column(:agreed_to_terms, false)
      sign_in not_agreed

      get new_trip_path

      expect(response).to redirect_to('/')
      expect(flash[:alert]).to eq('Please agree to terms and conditions.')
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

      it 'empty state does not mention inviting when trip_form_without_emails is on' do
        get trips_path

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('Group your spots into a trip: set the dates and pin the spots.')
        expect(response.body).not_to match(/invite/i)
        expect(response.body).not_to include('bring your crew along')
      end

      it 'lists a trip that already has stored emails, with the flag on' do
        trip = create(:trip, users: [user], name: 'Old Invites Run')
        create(:trip_email, trip: trip, email: 'pal@example.com')

        get trips_path
        expect(response.body).to include('Old Invites Run')
        get trip_path(trip)
        expect(response).to have_http_status(:ok)
        expect(response.body).to include('Old Invites Run')
      end
    end

    describe 'GET /trips/new' do
      it 'new shows no Emails field or invite text when trip_form_without_emails is on' do
        get new_trip_path

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('trip_name')
        expect(response.body).not_to include('trip_emails')
        expect(response.body).not_to include('trip[emails]')
        expect(response.body).not_to include('Participants')
        expect(response.body).not_to match(/receive an invite/i)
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

      it 'ignores trip[emails] when trip_form_without_emails is on: ' \
         'no trip_emails, no job, account, membership, push or email' do
        spot = create(:spot, users: [user])
        allow(PushNotifier).to receive(:notify)
        ActionMailer::Base.deliveries.clear

        perform_enqueued_jobs do
          post trips_path, params: { trip: base_attrs.merge(emails: 'a@example.com, b@example.com',
                                                            spots_attributes: { '0' => { id: spot.id } }) }
        end

        expect(response).to redirect_to(trips_path)
        expect(flash[:notice]).to eq('Trip was successfully created.')
        trip = user.trips.last
        expect(trip.spots).to contain_exactly(spot)
        expect(TripEmail.count).to eq(0)
        expect(enqueued_jobs + performed_jobs).to be_empty
        expect(trip.users).to contain_exactly(user)
        expect(User.where(email: %w[a@example.com b@example.com])).to be_empty
        expect(PushNotifier).not_to have_received(:notify)
        expect(ActionMailer::Base.deliveries).to be_empty
      end

      context 'with trip_form_without_emails off' do
        before { stub_trip_form_without_emails(false) }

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

        it 'new shows the Emails field when trip_form_without_emails is off' do
          get new_trip_path

          expect(response.body).to include('trip[emails]')
          expect(response.body).to include('Participants')
          expect(response.body).to include('Each recipient will receive an invite to the trip.')
        end

        it 'empty state reads as today when trip_form_without_emails is off' do
          get trips_path

          expect(response.body).to include('Group your spots into a trip and bring your crew along')
          expect(response.body).not_to include('Group your spots into a trip: set the dates and pin the spots.')
        end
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

    # QA (S2F-070): the flag as production stages it, keyed on the signed-in angler.
    describe 'trip_form_without_emails at the admins stage' do
      around do |example|
        key = FeatureFlag.key(:trip_form_without_emails)
        original = ENV.fetch(key, nil)
        ENV[key] = 'admins'
        example.run
      ensure
        ENV[key] = original
      end

      it 'hides the field from an admin and ignores the addresses they post' do
        admin = create(:user, :admin)
        sign_out user
        sign_in admin

        get new_trip_path
        expect(response.body).not_to include('trip[emails]')
        expect(response.body).not_to match(/receive an invite/i)

        post trips_path, params: { trip: base_attrs.merge(emails: 'a@example.com') }
        expect(response).to redirect_to(trips_path)
        expect(admin.trips.last.trip_emails).to be_empty
      end

      it 'keeps the field and stores valid addresses for a member outside the stage' do
        get new_trip_path
        expect(response.body).to include('trip[emails]')
        expect(response.body).to include('Each recipient will receive an invite to the trip.')

        post trips_path, params: { trip: base_attrs.merge(emails: 'a@example.com') }
        expect(user.trips.last.trip_emails.pluck(:email)).to eq(['a@example.com'])
      end

      it 'shows the new empty state to an admin and the old one to a member' do
        get trips_path
        expect(response.body).to include('Group your spots into a trip and bring your crew along')

        sign_out user
        sign_in create(:user, :admin)
        get trips_path
        expect(response.body).to include('Group your spots into a trip: set the dates and pin the spots.')
        expect(response.body).not_to match(/invite/i)
      end
    end

    describe 'trip_form_without_emails on: edge cases' do
      it 're-renders a rejected trip without the Emails field and stores nothing' do
        post trips_path, params: { trip: base_attrs.merge(name: '', emails: 'a@example.com') }

        expect(response).to have_http_status(:unprocessable_content)
        expect(response.body).to include('trip_name')
        expect(response.body).not_to include('trip[emails]')
        expect(response.body).not_to include('Participants')
        expect(TripEmail.count).to eq(0)
      end

      it 'silently ignores an invalid address list: trip created, no alert, nothing stored' do
        expect { post trips_path, params: { trip: base_attrs.merge(emails: 'not-an-email, ,;') } }
          .to change(user.trips, :count).by(1)

        expect(response).to redirect_to(trips_path)
        expect(flash[:notice]).to eq('Trip was successfully created.')
        expect(flash[:alert]).to be_nil
        expect(TripEmail.count).to eq(0)
      end

      it 'shows no Emails field in the iOS app variant' do
        get new_trip_path, headers: { 'User-Agent' => 'Spot2Fish iOS/1.0 Hotwire Native iOS; Turbo Native iOS; iPhone' }

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('trip_name')
        expect(response.body).not_to include('trip[emails]')
        expect(response.body).not_to match(/receive an invite/i)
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
