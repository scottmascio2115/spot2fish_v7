# frozen_string_literal: true

require 'rails_helper'

RSpec.describe SpotsController, type: :controller do
  let(:user) { create(:user) }
  let(:spot) { create(:spot, user_ids: [user.id]) }

  describe 'GET #index' do
    before { sign_in user }

    let!(:bass_spot) { create(:spot, name: 'Bass Cove', user_ids: [user.id]) }
    let!(:trout_spot) { create(:spot, name: 'Trout Run', user_ids: [user.id]) }

    context 'with a search query' do
      before { get :index, params: { q: 'bass' } }

      it 'assigns only spots matching the name' do
        expect(assigns(:spots)).to contain_exactly(bass_spot)
      end
    end

    context 'with sort newest (default)' do
      before { get :index }

      it 'orders spots newest first' do
        expect(assigns(:spots).to_a).to eq([trout_spot, bass_spot])
      end

      it 'renders the index template' do
        expect(response).to render_template(:index)
      end
    end

    context 'with sort oldest' do
      before { get :index, params: { sort: 'oldest' } }

      it 'orders spots oldest first' do
        expect(assigns(:spots).to_a).to eq([bass_spot, trout_spot])
      end
    end
  end

  describe 'GET #show' do
    it 'returns a successful response' do
      sign_in user
      get :show, params: { id: spot.id }
      expect(response).to be_successful
    end

    it 'renders the show template' do
      sign_in user
      get :show, params: { id: spot.id }
      expect(response).to render_template(:show)
    end

    it 'assigns the requested spot to @spot' do
      sign_in user
      get :show, params: { id: spot.id }
      expect(assigns(:spot)).to eq(spot)
    end
  end

  describe 'GET #new' do
    it 'returns a successful response' do
      sign_in user
      get :new
      expect(response).to be_successful
    end

    it 'renders the new template' do
      sign_in user
      get :new
      expect(response).to render_template(:new)
    end

    it 'assigns a new spot to @spot' do
      sign_in user
      get :new
      expect(assigns(:spot)).to be_a_new(Spot)
    end
  end

  describe 'POST #create' do
    let(:spot_params) { attributes_for(:spot) }

    before do
      sign_in user
    end

    context 'with valid parameters' do
      it 'creates a new spot' do
        expect do
          post :create, params: { spot: spot_params }
        end.to change(Spot, :count).by(1)
      end

      it 'assigns the newly created spot to @spot' do
        post :create, params: { spot: spot_params }
        expect(assigns(:spot)).to be_a(Spot)
        expect(assigns(:spot)).to be_persisted
      end

      it 'redirects to the spots index page' do
        post :create, params: { spot: spot_params }
        expect(response).to redirect_to(spots_path)
      end

      it 'sets the flash notice message' do
        post :create, params: { spot: spot_params }
        expect(flash[:notice]).to eq('Spot was successfully created.')
      end
    end

    context 'with invalid parameters' do
      before do
        spot_params[:name] = '' # Invalid name
      end

      it 'does not create a new spot' do
        expect do
          post :create, params: { spot: spot_params }
        end.not_to change(Spot, :count)
      end

      it 'renders the new template' do
        post :create, params: { spot: spot_params }
        expect(response).to render_template(:new)
      end

      it 'sets the status code to unprocessable entity' do
        post :create, params: { spot: spot_params }
        expect(response).to have_http_status(:unprocessable_content)
      end
    end
  end

  describe 'GET #edit' do
    context 'when user is signed in' do
      before { sign_in user }

      it 'renders the edit template' do
        get :edit, params: { id: spot.id }
        expect(response).to render_template(:edit)
      end
    end

    context 'when user is not signed in' do
      it 'redirects to the sign-in page' do
        get :edit, params: { id: spot.id }
        expect(response).to redirect_to(new_user_session_path)
      end
    end
  end

  describe 'PATCH #update' do
    let(:new_name) { 'New Spot Name' }

    context 'when user is signed in' do
      before { sign_in user }

      it 'updates the spot' do
        patch :update, params: { id: spot.id, spot: { name: new_name } }
        expect(spot.reload.name).to eq(new_name)
      end

      it 'redirects to the spots index page' do
        patch :update, params: { id: spot.id, spot: { name: new_name } }
        expect(response).to redirect_to(spots_path)
      end

      context 'when spot parameters are invalid' do
        let(:invalid_name) { '' }

        it 'renders the edit template' do
          patch :update, params: { id: spot.id, spot: { name: invalid_name } }
          expect(response).to render_template(:edit)
        end
      end
    end

    context 'when user is not signed in' do
      it 'does not update the spot' do
        patch :update, params: { id: spot.id, spot: { name: new_name } }
        expect(spot.reload.name).not_to eq(new_name)
      end

      it 'redirects to the sign-in page' do
        patch :update, params: { id: spot.id, spot: { name: new_name } }
        expect(response).to redirect_to(new_user_session_path)
      end
    end
  end

  describe 'DELETE #destroy' do
    context 'when user is signed in' do
      before { sign_in user }

      it 'destroys the spot' do
        delete :destroy, params: { id: spot.id }
        expect { spot.reload }.to raise_error ActiveRecord::RecordNotFound
      end

      it 'redirects to the spots index page' do
        delete :destroy, params: { id: spot.id }
        expect(response).to redirect_to(spots_path)
      end
    end

    context 'when user is not signed in' do
      it 'does not destroy the spot' do
        delete :destroy, params: { id: spot.id }
        expect { spot.reload }.not_to raise_error
      end

      it 'redirects to the sign-in page' do
        delete :destroy, params: { id: spot.id }
        expect(response).to redirect_to(new_user_session_path)
      end
    end
  end
end
