# frozen_string_literal: true

require 'rails_helper'

RSpec.describe TripsController, type: :controller do
  let(:user) { create(:user) }

  before do
    allow(TripSummaryKickoffJob).to receive(:perform_later).and_return(nil)
  end

  describe 'GET #new' do
    it 'renders the new template' do
      sign_in user
      get :new
      expect(response).to render_template(:new)
      expect(assigns(:trip)).to be_a_new(Trip)
    end
  end

  describe 'GET #index' do
    let(:user) { create(:user) }
    let(:trip1) { create(:trip) }
    let(:trip2) { create(:trip) }

    before do
      sign_in user
      user.trips << [trip1, trip2]
    end

    it 'assigns the user trips to @trips' do
      get :index

      expect(assigns(:trips)).to contain_exactly(trip1, trip2)
    end

    it 'renders the index template' do
      get :index

      expect(response).to render_template(:index)
    end
  end

  describe 'POST #create' do
    let(:valid_trip_params) { attributes_for(:trip) }

    before { sign_in user }

    ## Create trip
    context 'with valid parameters' do
      it 'creates a new trip and redirects to trips_path' do
        expect do
          post :create, params: { trip: valid_trip_params }
        end.to change(Trip, :count).by(1)

        expect(response).to redirect_to(trips_path)
      end
    end

    context 'with invalid parameters' do
      it 'renders the new template with unprocessable_content status for a blank name' do
        post :create, params: { trip: { name: '', start_date: DateTime.now, end_date: DateTime.now } }
        expect(response).to render_template(:new)
        expect(response).to have_http_status(:unprocessable_content)
      end

      it 'renders the new template with unprocessable_content status for a blank start date' do
        post :create, params: { trip: { name: 'foo', start_date: '', end_date: DateTime.now } }
        expect(response).to render_template(:new)
        expect(response).to have_http_status(:unprocessable_content)
      end

      it 'renders the new template for a blank end date' do
        post :create, params: { trip: { name: 'foo', start_date: DateTime.now, end_date: '' } }
        expect(response).to render_template(:new)
        expect(response).to have_http_status(:unprocessable_content)
      end
    end
  end
  ####

  ## Add spots to trip
  describe 'POST #create' do
    let(:user) { create(:user) }
    let(:spot1) { create(:spot) }
    let(:spot2) { create(:spot) }

    before do
      user.spots << spot1
      user.spots << spot2
      sign_in user
    end

    context 'with valid parameters' do
      let(:valid_trip_params) do
        attributes_for(:trip,
                       spots_attributes: { '0' => { id: spot1.id, _destroy: false },
                                           '1701485937567' => { id: spot2.id, _destroy: false } })
      end

      it 'creates a new trip and adds spots to the trip' do
        expect do
          post :create, params: { trip: valid_trip_params }
        end.to change(Trip, :count).by(1)

        created_trip = Trip.last
        expect(created_trip.spots).to include(spot1, spot2)
      end

      it 'creates one spot_trips row per spot' do
        expect do
          post :create, params: { trip: valid_trip_params }
        end.to change(SpotTrip, :count).by(2)
      end

      it 'adds the trip to current_user.trips' do
        expect do
          post :create, params: { trip: valid_trip_params }
        end.to change(user.trips, :count).by(1)

        created_trip = user.trips.last
        expect(created_trip.spots).to include(spot1, spot2)
      end
    end

    context 'without spot ids' do
      let(:valid_trip_params) do
        attributes_for(:trip,
                       spots_attributes: { '0' => { id: '', _destroy: false },
                                           '1701485937567' => { id: '', _destroy: false } })
      end

      it 'creates a new trip' do
        expect do
          post :create, params: { trip: valid_trip_params }
        end.to change(user.trips, :count).by(1)
      end

      it 'does not add spots to trip' do
        expect do
          post :create, params: { trip: valid_trip_params }
        end.to change(user.trips, :count).by(1)

        created_trip = user.trips.last
        expect(created_trip.spots).to be_empty
      end
    end
  end
  ####

  ## Add emails to trip
  describe 'POST #create' do
    before do
      sign_in user
    end

    let(:user) { create(:user) }
    let(:valid_params) do
      {
        trip: {
          name: 'Test Trip',
          start_date: Time.zone.today,
          end_date: Time.zone.today + 1.week,
          emails: 'test1@example.com, test2@example.com'
        }
      }
    end

    it 'creates a new trip' do
      expect do
        post :create, params: valid_params
      end.to change(Trip, :count).by(1)
    end

    it 'does not create trip emails when trip_form_without_emails is on' do
      expect do
        post :create, params: valid_params
      end.to change(Trip, :count).by(1)

      expect(TripEmail.count).to eq(0)
      expect(assigns(:trip).trip_emails).to be_empty
      expect(response).to redirect_to(trips_path)
    end

    it 'redirects to trips index' do
      post :create, params: valid_params
      expect(response).to redirect_to(trips_path)
    end

    it 'sets a flash notice' do
      post :create, params: valid_params
      expect(flash[:notice]).to be_present
    end

    context 'with trip_form_without_emails off' do
      before do
        allow(FeatureFlag).to receive(:enabled?).and_call_original
        allow(FeatureFlag).to receive(:enabled?).with(:trip_form_without_emails, anything).and_return(false)
      end

      it 'creates a new trip emails' do
        expect do
          post :create, params: valid_params
        end.to change(TripEmail, :count).by(2)
      end

      it 'adds emails to the trip' do
        post :create, params: valid_params
        expect(assigns(:trip).trip_emails.count).to eq(2)
      end

      context 'with invalid email' do
        let(:invalid_params) do
          {
            trip: {
              name: '',
              start_date: Time.zone.today,
              end_date: Time.zone.today + 1.week,
              emails: 'invalid_email'
            }
          }
        end

        it 'does not add emails to the trip' do
          post :create, params: invalid_params
          expect(assigns(:trip).trip_emails.count).to eq(0)
        end
      end
    end
  end
  ###

  describe 'login' do
    context 'when not logged in' do
      let(:valid_params) do
        {
          trip: {
            name: 'Test Trip',
            start_date: Time.zone.today,
            end_date: Time.zone.today + 1.week,
            spots_attributes: [{ name: 'Spot 1' }, { name: 'Spot 2' }],
            emails: 'test1@example.com, test2@example.com'
          }
        }
      end

      it 'redirects to login page' do
        post :create, params: valid_params
        expect(response).to redirect_to(new_user_session_path)
      end
    end
  end
end
