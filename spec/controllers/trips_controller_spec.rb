# frozen_string_literal: true

require 'rails_helper'

RSpec.describe TripsController, type: :controller do
  let(:user) { create(:user) }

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

      expect(assigns(:trips)).to match_array([trip1, trip2])
    end

    it 'renders the index template' do
      get :index

      expect(response).to render_template(:index)
    end
  end

  describe 'POST #create' do
    let(:valid_trip_params) { attributes_for(:trip) }

    before { sign_in user }

    context 'with valid parameters' do
      it 'creates a new trip and redirects to trips_path' do
        expect do
          post :create, params: { trip: valid_trip_params }
        end.to change(Trip, :count).by(1)

        expect(response).to redirect_to(trips_path)
      end
    end

    context 'with invalid parameters' do
      it 'renders the new template with unprocessable_entity status' do
        post :create, params: { trip: { name: '', start_date: DateTime.now, end_date: DateTime.now } }
        expect(response).to render_template(:new)
        expect(response).to have_http_status(:unprocessable_entity)
      end

      it 'renders the new template with unprocessable_entity status' do
        post :create, params: { trip: { name: 'foo', start_date: '', end_date: DateTime.now } }
        expect(response).to render_template(:new)
        expect(response).to have_http_status(:unprocessable_entity)
      end

      it 'renders the new template with unprocessable_entity status' do
        post :create, params: { trip: { name: 'foo', start_date: DateTime.now, end_date: '' } }
        expect(response).to render_template(:new)
        expect(response).to have_http_status(:unprocessable_entity)
      end
    end

    ## TODO
    # context 'with Turbo Stream format' do
    #   it 'responds with Turbo Stream' do
    #     post :create, params: { trip: valid_trip_params }, format: :turbo_stream
    #     expect(response).to have_http_status(:success)
    #     expect(response).to render_template('create.turbo_stream.erb')
    #   end
    # end
  end

  describe 'POST #create' do
    let(:user) { create(:user) }
    let(:spot1) { create(:spot) }
    let(:spot2) { create(:spot) }

    before do
      user.spots << spot1
      user.spots << spot2
    end

    before { sign_in user }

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
end
