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

      # S2F-210 (delete_confirm): the trip's Delete link asks first; with the flag off it is as before.
      describe 'the Delete trip link' do
        let(:trip) { create(:trip, users: [user], creator: user, name: 'Doomed') }
        let(:delete_link) { response.parsed_body.at_css(%(a[href="#{trip_path(trip)}"][data-turbo-method="delete"])) }

        it 'asks "Delete this trip?" before deleting with delete_confirm on' do
          get trip_path(trip)

          expect(delete_link.text).to include('Delete Doomed Trip')
          expect(delete_link['data-turbo-confirm']).to eq("Delete this trip? This can't be undone.")
        end

        it 'renders without a confirm, as before, with delete_confirm off' do
          allow(FeatureFlag).to receive(:enabled?).and_call_original
          allow(FeatureFlag).to receive(:enabled?).with(:delete_confirm, anything).and_return(false)

          get trip_path(trip)

          expect(delete_link.text).to include('Delete Doomed Trip')
          expect(delete_link.attributes.keys)
            .to contain_exactly('href', 'class', 'data-method', 'data-turbo-method', 'rel')
        end
      end

      # allow_n_plus_one: the trip page's spot cards (spots/_spot) already query per spot on main; this
      # card (S2F-155) only orders them and leaves the partial alone.
      it "shows the trip's spot cards in name order", :allow_n_plus_one do
        trip = create(:trip, users: [user], creator: user, name: 'Ordered')
        # Created and added out of name order.
        charlie, alpha, bravo = %w[Charlie Alpha Bravo].map { |name| create(:spot, users: [user], name: name) }
        [bravo, charlie, alpha].each { |spot| trip.spots << spot }

        get trip_path(trip)

        titles = response.parsed_body.css('turbo-frame#spots .m3-spot-card__title').map { |title| title.text.strip }
        expect(titles).to eq(%w[Alpha Bravo Charlie])
      end

      # allow_n_plus_one: the trip page's spot cards (spots/_spot) already query per spot on main; this
      # card (S2F-155) only orders them and leaves the partial alone.
      it 'shows the spot cards in name order with trip_forecast off', :allow_n_plus_one do
        allow(FeatureFlag).to receive(:enabled?).and_call_original
        allow(FeatureFlag).to receive(:enabled?).with(:trip_forecast, anything).and_return(false)
        trip = create(:trip, users: [user], creator: user, name: 'Ordered')
        # Created and added out of name order.
        charlie, alpha, bravo = %w[Charlie Alpha Bravo].map { |name| create(:spot, users: [user], name: name) }
        [bravo, charlie, alpha].each { |spot| trip.spots << spot }

        get trip_path(trip)

        expect(response.parsed_body.css('.trip-forecast')).to be_empty
        titles = response.parsed_body.css('turbo-frame#spots .m3-spot-card__title').map { |title| title.text.strip }
        expect(titles).to eq(%w[Alpha Bravo Charlie])
      end

      it 'still redirects a non-member to Spots with Record not found' do
        trip = create(:trip, users: [creator], creator: creator, name: 'Not Yours')
        get trip_path(trip)

        expect(response).to redirect_to(spots_path)
        expect(flash[:alert]).to eq('Record not found')
      end
    end

    # S2F-081 risk gap: TripsController#forecast, its record_not_found override
    # and set_trip's new `only:`. NWS is faked at the client boundary.
    describe 'GET /trips/:id/forecast' do
      include ActiveSupport::Testing::TimeHelpers

      let(:today) { Date.new(2026, 6, 12) }
      let(:spot) { create(:spot, users: [user], name: 'Lake Harriet', lat: 44.987654, long: -93.123456) }
      let(:period) do
        starts = Time.new(2026, 6, 13, 6, 0, 0, '-05:00')
        NwsForecast::Period.new(name: 'Saturday', starts_at: starts, ends_at: starts + 12.hours,
                                temperature_f: 72, wind_speed: '10 to 15 mph', wind_direction: 'NW',
                                gust_mph: 25, precip_pct: 20, short_forecast: 'Partly Sunny')
      end

      before do
        travel_to Time.utc(2026, 6, 12, 15, 0, 0)
        allow(NwsForecast).to receive(:for).and_return(NwsForecast::Result.new(status: :ok, periods: [period]))
      end

      def trip_on(first_day, last_day = first_day, users: [user])
        create(:trip, name: 'Lake weekend', users: users, creator: users.first,
                      start_date: first_day.to_time(:utc) + 8.hours, end_date: last_day.to_time(:utc) + 17.hours)
          .tap { |trip| trip.spots << spot }
      end

      def stub_trip_forecast(enabled)
        allow(FeatureFlag).to receive(:enabled?).and_call_original
        allow(FeatureFlag).to receive(:enabled?).with(:trip_forecast, anything).and_return(enabled)
      end

      it 'renders the frame to a member, without the application layout' do
        get forecast_trip_path(trip_on(today + 1))

        expect(response).to have_http_status(:ok)
        frame = response.parsed_body.at_css('turbo-frame#trip_forecast')
        expect(frame).to be_present
        expect(frame.text).to include('Lake Harriet',
                                      'Saturday: 72°F · NW 10 to 15 mph, gusts to 25 mph · 20% rain · Partly Sunny',
                                      'Forecast from the National Weather Service')
        expect(response.body).not_to include('<html', '44.987654', '-93.123456')
        expect(NwsForecast).to have_received(:for).once
      end

      it 'renders the frame to a member who did not create the trip' do
        trip = trip_on(today, users: [create(:user), user])

        get forecast_trip_path(trip)

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('Lake Harriet')
      end

      it 'answers a non-member with a plain 404, not the Spots redirect, and calls nobody' do
        owner = create(:user)
        trip = trip_on(today, users: [owner])

        get forecast_trip_path(trip)

        expect(response).to have_http_status(:not_found)
        expect(response.location).to be_nil
        expect(response.body).to be_empty
        expect(flash[:alert]).to be_nil
        expect(NwsForecast).not_to have_received(:for)
      end

      it 'answers a trip id that does not exist with a plain 404' do
        get forecast_trip_path(id: Trip.maximum(:id).to_i + 1000)

        expect(response).to have_http_status(:not_found)
        expect(response.location).to be_nil
      end

      it '404s without calling NWS when trip_forecast is off for the viewer' do
        stub_trip_forecast(false)

        get forecast_trip_path(trip_on(today))

        expect(response).to have_http_status(:not_found)
        expect(NwsForecast).not_to have_received(:for)
      end

      it 'keeps the trip page as before when trip_forecast is off: no card, no frame' do
        stub_trip_forecast(false)

        get trip_path(trip_on(today))

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('Lake Weekend', 'Lake Harriet')
        expect(response.parsed_body.at_css('turbo-frame#trip_forecast')).to be_nil
        expect(response.body).not_to include('Loading forecast', 'Forecast from the National Weather Service')
      end

      it '404s without calling NWS for a trip starting 7 days from now (just past the window)' do
        get forecast_trip_path(trip_on(today + 7, today + 8))

        expect(response).to have_http_status(:not_found)
        expect(NwsForecast).not_to have_received(:for)
      end

      it 'renders the frame for a trip starting 6 days from now (last day in the window)' do
        get forecast_trip_path(trip_on(today + 6))

        expect(response).to have_http_status(:ok)
      end

      it '404s without calling NWS for a trip that ended yesterday' do
        get forecast_trip_path(trip_on(today - 2, today - 1))

        expect(response).to have_http_status(:not_found)
        expect(NwsForecast).not_to have_received(:for)
      end

      it 'renders the frame for a trip that ends today' do
        get forecast_trip_path(trip_on(today - 2, today))

        expect(response).to have_http_status(:ok)
      end

      it 'redirects a signed-out visitor to sign in without calling NWS' do
        trip = trip_on(today)
        sign_out user

        get forecast_trip_path(trip)

        expect(response).to redirect_to(new_user_session_path)
        expect(NwsForecast).not_to have_received(:for)
      end

      it 'sends a member without terms to the EULA page without calling NWS' do
        trip = trip_on(today)
        user.update_column(:agreed_to_terms, false)

        get forecast_trip_path(trip)

        expect(response).to redirect_to('/')
        expect(flash[:alert]).to eq('Please agree to terms and conditions.')
        expect(NwsForecast).not_to have_received(:for)
      end

      it 'leaves show and destroy redirecting a non-member to Spots' do
        trip = trip_on(today, users: [create(:user)])

        get trip_path(trip)
        expect(response).to redirect_to(spots_path)
        expect(flash[:alert]).to eq('Record not found')

        expect { delete trip_path(trip) }.not_to change(Trip, :count)
        expect(response).to redirect_to(spots_path)
        expect(flash[:alert]).to eq('Record not found')
      end
    end
  end
end
